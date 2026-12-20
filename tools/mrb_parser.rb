# frozen_string_literal: true

# RITE バイナリ (.mrb) パーサー
# mruby の mrbc が出力する RITE 形式のバイトコードを解析し、
# IREP (命令列、定数プール、シンボル) を抽出します。

require_relative "opcode_table"

module FaRuby
  # RITE バイナリヘッダー (20 bytes)
  class RiteHeader
    MAGIC = "RITE"
    HEADER_SIZE = 20

    attr_reader :binary_ident, :binary_version, :binary_size,
                :compiler_name, :compiler_version

    def initialize(data)
      raise "Data too short for RITE header" if data.bytesize < HEADER_SIZE

      @binary_ident     = data[0, 4]
      @binary_version   = data[4, 4]
      @binary_size      = data[8, 4].unpack1("N")   # big-endian uint32
      @compiler_name    = data[12, 4]
      @compiler_version = data[16, 4]

      raise "Invalid RITE magic: #{@binary_ident.inspect}" unless @binary_ident == MAGIC
    end

    def to_s
      "RITE #{@binary_version} size=#{@binary_size} compiler=#{@compiler_name}#{@compiler_version}"
    end
  end

  # IREP 内の定数プールエントリ
  class PoolEntry
    TYPES = {
      0 => :string,
      1 => :int32,
      2 => :short_string,
      3 => :int64,
      5 => :float,
      7 => :bigint,
    }.freeze

    attr_reader :type, :value

    def initialize(type, value)
      @type = type
      @value = value
    end

    def to_s
      "#{@type}:#{@value}"
    end
  end

  # IREP レコード
  class Irep
    attr_reader :nlocals, :nregs, :rlen, :clen, :ilen,
                :instructions, :pool, :symbols, :children

    def initialize
      @nlocals = 0
      @nregs = 0
      @rlen = 0
      @clen = 0
      @ilen = 0
      @instructions = []  # raw bytes
      @pool = []
      @symbols = []
      @children = []
    end

    attr_writer :nlocals, :nregs, :rlen, :clen, :ilen, :instructions

    def add_pool_entry(entry)
      @pool << entry
    end

    def add_symbol(sym)
      @symbols << sym
    end

    def add_child(child)
      @children << child
    end

    def to_s
      "IREP nlocals=#{@nlocals} nregs=#{@nregs} rlen=#{@rlen} clen=#{@clen} " \
        "ilen=#{@ilen} pool=#{@pool.size} syms=#{@symbols.size}"
    end
  end

  # メインパーサー
  class MrbParser
    attr_reader :header, :irep

    def initialize(data)
      @data = data.b  # バイナリモードで扱う
      @pos = 0
    end

    def parse
      @header = parse_header
      parse_sections
      rewrite_index_sends(@irep) if @irep
      rewrite_scoped_constants(@irep) if @irep
      self
    end

    private

    # 添字への複合代入を専用命令に置き換える
    #
    # **`x[i] op= v` は `[]` と `[]=` のメソッド呼び出しになります。** 素の
    # `x[i]` と `x[i] = v` が OP_GETIDX / OP_SETIDX なのに、複合代入だけ
    # メソッド呼び出しになるのは mruby の出し方です。そのままでは
    # `$DM[a] |= 1 << 3` も `a[0] += 1` も未対応のメソッドで止まります。
    #
    # **OP_GETIDX / OP_SETIDX はレジスタの並びまで同じ**なので、ここで
    # 置き換えます。OP_SEND は 4 バイト、専用命令は 2 バイトなので、
    # 残りは OP_NOP で埋めて**長さを変えません** (飛び先がずれるため)。
    #
    #   OP_SEND a, [], 1   →  OP_GETIDX a + OP_NOP × 2
    #   OP_SEND a, []=, 2  →  OP_SETIDX a + OP_NOP × 2
    #
    # 引数 2 個の `[]` ($DML[100, 3] の連続読み) はそのままにします。
    # あちらは連続した値を配列にするもので、意味が違います。
    #
    # VM は 1 行も増えません。**組み込みメソッドを増やすと OP_SEND の中で
    # デバイスアクセスをもう一式持つことになり**、いちばん大きいスクリプトが
    # KV Studio の上限に近づきます。
    def rewrite_index_sends(irep)
      bytes = irep.instructions.b.bytes
      each_instruction(bytes) do |pc, op, wide|
        # **b が 2 バイトのものは触りません** (OP_EXT2 の次)
        next if wide

        # OP_SEND は a=レシーバ、b=シンボル、c=引数の数
        next unless op == OP_SEND
        next unless (target = index_opcode_for(irep.symbols[bytes[pc + 2]], bytes[pc + 3]))

        bytes[pc]     = target       # a (pc + 1) はそのまま使える
        bytes[pc + 2] = OP_NOP
        bytes[pc + 3] = OP_NOP
      end
      irep.instructions = bytes.pack("C*")
      irep.children.each { |child| rewrite_index_sends(child) }
    end

    OP_NOP    = 0x00
    OP_GETIDX = 0x23
    OP_SETIDX = 0x24
    OP_SEND   = 0x2F
    # オペランド b を 2 バイトにする前置命令 (mruby)
    OP_EXT2   = 0x67

    def index_opcode_for(symbol, argc)
      return OP_GETIDX if symbol == "[]" && argc == 1
      return OP_SETIDX if symbol == "[]=" && argc == 2

      nil
    end

    # `C::LIMIT` を 1 つの名前に畳む
    #
    # **`OP_GETMCNST` / `OP_SETMCNST` は実装しません。** VM に足すと
    # いちばん大きいスクリプトが KV Studio の上限に近づきます。どちらも
    # `OP_GETCONST` / `OP_SETCONST` と同じ `:BB` なので、**長さを変えずに**
    # ここで書き換えられます (飛び先がずれません)。
    #
    #   OP_GETCONST R[1], C         OP_GETCONST R[1], C      (そのまま)
    #   OP_GETMCNST 1, LIMIT    →   OP_GETCONST R[1], C::LIMIT
    #
    # **クラスの中で定義した定数も同じ名前に畳みます。**
    # `class C; LIMIT = 7; end` の `LIMIT` は Ruby では `C::LIMIT` なので、
    # 定義 (クラス本体の `OP_SETCONST`) とクラスの中からの読みを
    # `C::LIMIT` に揃えないと、外からの `C::LIMIT` が別の枠を指します。
    #
    # **クラスの外から素の名前では読めなくなります。** 以前は名前が 1 つの
    # 空間だったので `C` の中で定義した定数を外から `LIMIT` で読めて
    # いました。いまは代入の無い定数になるので、`PlcCodegen` が
    # 「代入されていない」と止めます (黙って nil にはなりません)。
    #
    # **ここに置くのは 3 つの出力が同じ書き換えを使うため**です (PLC・
    # i8080・シミュレータ)。どのバックエンドも素の `OP_GETCONST` しか
    # 知りません。
    def rewrite_scoped_constants(irep, scope = nil, assigned = nil)
      fold_constants(irep, scope, assigned)
      bodies = class_bodies(irep)
      irep.children.each_with_index do |child, i|
        if (name = bodies[i])
          # クラス本体。**その中の def とブロックも同じ名前空間**
          rewrite_scoped_constants(child, name, constants_assigned_in(child))
        else
          rewrite_scoped_constants(child, scope, assigned)
        end
      end
    end

    OP_GETCONST = 0x1D
    OP_SETCONST = 0x1E
    OP_GETMCNST = 0x1F
    OP_SETMCNST = 0x20
    OP_CLASS    = 0x5C
    OP_EXEC     = 0x5E

    # 1 つの irep の中の定数の命令を畳む
    #
    # **クラスを置いたレジスタを覚えておきます。** `C::LIMIT` は
    # `OP_GETCONST` でクラスを置いてから `OP_GETMCNST` が同じレジスタを
    # 読む形で出てきます (代入は `R[a+1]` 側がクラス)。覚えたレジスタは
    # **他の命令が書き込み先に取った時点で忘れます** — 覚え違いをすると
    # 畳む相手を間違えるので、迷ったら畳まずに残します
    # (`PlcCodegen#check_scoped_constants` が止めます)。
    def fold_constants(irep, scope, assigned)
      bytes = irep.instructions.b.bytes
      plan = []          # [pc, 新しいオペコード, 元のシンボル番号, 畳んだ名前]
      kept = Hash.new(0) # シンボル番号 => 畳まないままの参照の数
      in_register = {}

      each_instruction(bytes) do |pc, op, wide|
        # **b が 2 バイトのものは触りません** (`OP_EXT2` の次)。1 バイトの枠に
        # 畳めないので、畳めなかった形として `check_scoped_constants` が拾います
        next if wide

        a = bytes[pc + 1]
        # **オペランドが 1 つの命令もあります** (`OP_STOP` など)。
        # 末尾では `pc + 2` が無いので、名前を引く前に見ます
        b = bytes[pc + 2]
        name = b && irep.symbols[b]

        case op
        when OP_GETCONST, OP_SETCONST
          if scope && name && assigned&.include?(name)
            plan << [pc, op, b, "#{scope}::#{name}"]
            in_register.delete(a)
          else
            kept[b] += 1
            # クラス名かもしれない。次の `OP_GETMCNST` の相手になる
            in_register[a] = name if op == OP_GETCONST && name
          end
        when OP_GETMCNST, OP_SETMCNST
          # 読みはクラスが `R[a]`、代入は `R[a + 1]` (mruby の並び)
          outer = in_register[op == OP_GETMCNST ? a : a + 1]
          if outer && name
            folded = op == OP_GETMCNST ? OP_GETCONST : OP_SETCONST
            plan << [pc, folded, b, "#{outer}::#{name}"]
          else
            kept[b] += 1
          end
          in_register.delete(a)
        else
          # 書き込み先はどの命令もオペランド a。覚えていたら忘れる
          in_register.delete(a)
        end
      end

      apply_constant_plan(irep, bytes, plan, kept)
    end

    # 畳む計画をバイト列に書き戻す
    #
    # **名前を書き換えるだけで済むなら、そうします。** 畳んだ先が 1 つで、
    # 畳まない参照も無ければ、シンボル表の名前を入れ替えれば足ります。
    # 足してしまうと**どこからも指されない名前**が表に残り、用途が
    # 決まらないのでメソッド名として番号を 1 つ食います。
    def apply_constant_plan(irep, bytes, plan, kept)
      return if plan.empty?

      index_of = {}
      plan.group_by { |(_, _, b, _)| b }.each do |b, group|
        folded = group.map(&:last).uniq
        if folded.size == 1 && kept[b].zero?
          irep.symbols[b] = folded.first
          index_of[[b, folded.first]] = b
        else
          # 1 つの irep が 2 つのクラスの同じ名前の定数を読んでいる。
          # **番号を分けないと同じ枠になります**
          folded.each { |name| index_of[[b, name]] = symbol_index_for(irep, name) }
        end
      end

      plan.each do |pc, op, b, name|
        bytes[pc]     = op
        bytes[pc + 2] = index_of.fetch([b, name])
      end
      irep.instructions = bytes.pack("C*")
    end

    # その名前のシンボル番号。無ければ足す
    #
    # **256 を超えたら生成の前に止まります** (`check_symbols_per_irep`)。
    # オペランドが 1 バイトなので、超えた番号は書けません。
    def symbol_index_for(irep, name)
      index = irep.symbols.index(name)
      return index if index

      irep.add_symbol(name)
      irep.symbols.size - 1
    end

    # どの子 irep がどのクラスの本体か
    #
    # **`OP_EXEC` が指す子がクラス本体です。** `OP_CLASS` がどのレジスタに
    # どの名前を置いたかを覚えておけば、相手の名前が分かります。
    def class_bodies(irep)
      bodies = {}
      in_register = {}
      bytes = irep.instructions.b.bytes
      each_instruction(bytes) do |pc, op, wide|
        next if wide   # b が 2 バイト。名前を 1 バイトでは引けません

        a = bytes[pc + 1]
        case op
        when OP_CLASS then in_register[a] = irep.symbols[bytes[pc + 2]]
        when OP_EXEC  then bodies[bytes[pc + 2]] = in_register[a] if in_register[a]
        end
      end
      bodies
    end

    # その irep とその子孫で代入されている定数の名前
    #
    # **入れ子のクラスは数えません。** 別の名前空間なので、外側の名前に
    # 畳むと間違えます。
    def constants_assigned_in(irep)
      bytes = irep.instructions.b.bytes
      names = []
      each_instruction(bytes) do |pc, op, wide|
        names << irep.symbols[bytes[pc + 2]] if op == OP_SETCONST && !wide
      end
      bodies = class_bodies(irep)
      irep.children.each_with_index do |child, i|
        names.concat(constants_assigned_in(child)) unless bodies.key?(i)
      end
      names.compact
    end

    # 命令を 1 つずつ渡す。**長さは format から引きます**
    # 命令を順に渡す。3 つ目は **b が 2 バイトか** (`OP_EXT2` の次)
    #
    # **長さを間違えると以降が全部ずれます。** mruby は b が 255 を超えると
    # `OP_EXT2` を前に置き、その命令だけ 1 バイト長くなります。書き換える側は
    # `wide` の命令に手を出しません — 1 バイトの枠に畳めないためです
    def each_instruction(bytes)
      pc = 0
      wide = false
      while pc < bytes.size
        op = bytes[pc]
        info = OpcodeTable::MRUBY_OPCODES[op]
        break unless info # 知らない命令。長さが分からないのでここで止める

        yield pc, op, wide
        pc += 1 + OpcodeTable::FORMAT_SIZES.fetch(info[1], 0) +
              (wide ? wide_extra(info[1]) : 0)
        wide = op == OP_EXT2
      end
    end

    # `OP_EXT2` が付いたときに増えるバイト数 (b が 1 バイトの形式だけ)
    def wide_extra(format)
      sizes = OpcodeTable::FORMAT_OPERANDS.fetch(format, [])
      sizes.size >= 2 && sizes[1] == 1 ? 1 : 0
    end

    def parse_header
      header = RiteHeader.new(@data[@pos, RiteHeader::HEADER_SIZE])
      @pos += RiteHeader::HEADER_SIZE
      header
    end

    def parse_sections
      while @pos < @data.bytesize
        section_ident = @data[@pos, 4]
        section_size = @data[@pos + 4, 4].unpack1("N")

        case section_ident
        when "IREP"
          parse_irep_section(section_size)
        when "END\x00"
          break
        else
          # 未知のセクション (DBG, LVAR 等) はスキップ
          @pos += section_size
        end
      end
    end

    def parse_irep_section(section_size)
      section_start = @pos
      @pos += 8  # section_ident (4) + section_size (4)

      # IREP セクションヘッダーの rite_version (4 bytes)
      _rite_version = @data[@pos, 4]
      @pos += 4

      # トップレベル IREP を再帰的にパース
      @irep = parse_irep_record

      # セクション末尾まで移動
      @pos = section_start + section_size
    end

    def parse_irep_record
      irep = Irep.new

      # record_size (4 bytes)
      _record_size = read_uint32

      # nlocals (2), nregs (2), rlen (2), clen (2)
      irep.nlocals = read_uint16
      irep.nregs   = read_uint16
      irep.rlen    = read_uint16
      irep.clen    = read_uint16

      # ilen (4) - 命令バイト数
      irep.ilen = read_uint32

      # 命令バイト列
      irep.instructions = read_bytes(irep.ilen)

      # catch handler table (clen * 13 bytes)
      @pos += irep.clen * 13

      # 定数プール
      plen = read_uint16
      plen.times do
        irep.add_pool_entry(parse_pool_entry)
      end

      # シンボルテーブル
      slen = read_uint16
      slen.times do
        irep.add_symbol(parse_symbol)
      end

      # 子 IREP を再帰的にパース
      irep.rlen.times do
        irep.add_child(parse_irep_record)
      end

      irep
    end

    def parse_pool_entry
      type_byte = read_uint8

      case type_byte
      when 0  # IREP_TT_STR
        len = read_uint16
        value = read_bytes(len)
        @pos += 1  # null terminator
        PoolEntry.new(:string, value)
      when 1  # IREP_TT_INT32
        value = @data[@pos, 4].unpack1("N")
        # 符号付き変換
        value -= 0x1_0000_0000 if value >= 0x8000_0000
        @pos += 4
        PoolEntry.new(:int32, value)
      when 2  # IREP_TT_SSTR (short string)
        len = read_uint16
        value = read_bytes(len)
        @pos += 1  # null terminator
        PoolEntry.new(:short_string, value)
      when 3  # IREP_TT_INT64
        hi = @data[@pos, 4].unpack1("N")
        lo = @data[@pos + 4, 4].unpack1("N")
        value = (hi << 32) | lo
        value -= (1 << 64) if value >= (1 << 63)
        @pos += 8
        PoolEntry.new(:int64, value)
      when 5  # IREP_TT_FLOAT
        # 実数だけはリトルエンディアン。整数や長さは RITE 形式に従って
        # ビッグエンディアンだが、mruby の dump.c は double をネイティブの
        # バイト順のまま書き出すため (x86 でビルドした mrbc の出力を前提)。
        value = @data[@pos, 8].unpack1("E")
        @pos += 8
        PoolEntry.new(:float, value)
      when 7  # IREP_TT_BIGINT
        len = read_uint8
        sign = read_uint8
        digits = read_bytes(len)
        PoolEntry.new(:bigint, { sign: sign, digits: digits })
      else
        raise "Unknown pool type: #{type_byte} at pos #{@pos}"
      end
    end

    def parse_symbol
      len = read_uint16
      if len == 0xFFFF
        nil  # 空シンボル
      else
        sym = read_bytes(len)
        @pos += 1  # null terminator
        sym
      end
    end

    # バイナリ読み取りヘルパー
    def read_uint8
      val = @data.getbyte(@pos)
      @pos += 1
      val
    end

    def read_uint16
      val = @data[@pos, 2].unpack1("n")  # big-endian uint16
      @pos += 2
      val
    end

    def read_uint32
      val = @data[@pos, 4].unpack1("N")  # big-endian uint32
      @pos += 4
      val
    end

    def read_bytes(len)
      val = @data[@pos, len]
      @pos += len
      val
    end
  end
end

# コマンドラインから実行した場合
if __FILE__ == $0
  if ARGV.empty?
    puts "Usage: ruby mrb_parser.rb <file.mrb>"
    exit 1
  end

  data = File.binread(ARGV[0])
  parser = FaRuby::MrbParser.new(data).parse

  puts "=== RITE Header ==="
  puts parser.header

  puts "\n=== Top-level IREP ==="
  puts parser.irep

  puts "\n=== Instructions (hex) ==="
  parser.irep.instructions.each_byte.each_with_index do |b, i|
    print format("%02x ", b)
    puts if (i + 1) % 16 == 0
  end
  puts

  unless parser.irep.pool.empty?
    puts "\n=== Pool ==="
    parser.irep.pool.each_with_index { |e, i| puts "  [#{i}] #{e}" }
  end

  unless parser.irep.symbols.empty?
    puts "\n=== Symbols ==="
    parser.irep.symbols.each_with_index { |s, i| puts "  [#{i}] #{s || '(nil)'}" }
  end
end
