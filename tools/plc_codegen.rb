# frozen_string_literal: true

# PLC コードジェネレータ
# 解析済み IREP から KV スクリプト用のメモリ初期化コードを生成します。

require_relative "mrb_parser"
require_relative "vm_constants"
require_relative "memory_layout"
require_relative "device_syntax"
require_relative "disasm"
require_relative "array_new_check"
require_relative "features"
require "set"
require "plc_access"

module FaRuby
  # 生成対象がメモリ配置に収まらない場合に発生
  # CodegenError は tools/device_syntax.rb で定義しています

  class PlcCodegen
    include VmConstants

    attr_reader :layout

    # encoding はソースの文字コード (ENCODING_*)。バイト列の変換には使わず、
    # `length` と `[]` が文字の切れ目を見つけるために VM へ渡すだけです。
    def initialize(irep, steps_per_cycle: 50, layout: MemoryLayout.default,
                   encoding: ENCODING_UTF8, device_syntax: DeviceSyntax.keyence,
                   features: Features.all)
      @irep = irep
      @steps_per_cycle = steps_per_cycle
      @layout = layout
      @encoding = encoding
      @device_syntax = device_syntax
      @features = features
    end

    # この機種に載せる機能 (tools/features.rb)
    #
    # **外した機能を使っていたら転送の前に止めます。**
    attr_reader :features

    # Ruby プログラムに書いたデバイスの読み方
    #
    # **メーカーごとに違います** (tools/device_syntax.rb)。名前も、アドレスの
    # 数え方も違うので、機種の表から引きます。
    attr_reader :device_syntax

    attr_reader :encoding

    # irep を並べ、それぞれの領域内の位置を決めたもの
    #
    # メソッドを定義すると本体が子 irep になります。バイトコード・定数プール・
    # シンボル表は全 irep で 1 つの領域を分け合い、各 irep の位置を IREP
    # テーブルに入れて実行時に引きます。
    #
    # 並びは **階層ごと**です。上の階層から順に、同じ階層の兄弟をまとめて
    # 並べます。こうすると同じ親の子が連続するため、親の
    # 「最初の子の番号」に `OP_METHOD` のオペランド (親から見た子の番号) を
    # 足すだけで通し番号になります。深さ優先では子が離れて足し算できません。
    def irep_entries
      @irep_entries ||= build_irep_entries
    end

    # 各領域が上限を超えていないか検証する
    # 超えたまま生成すると隣接領域 (定数プール → シンボル表等) を
    # 破壊するため、生成前に必ず呼ぶ。
    def validate!
      list = irep_entries.map { |e| e[:irep] }
      check_limit("irep の数", list.size, layout.max_ireps)
      check_limit("レジスタ数", list.map(&:nregs).max, layout.max_regs)
      check_limit("バイトコード長", list.sum(&:ilen), layout.max_bytecode)
      check_limit("定数プールのエントリ数", list.sum { |i| i.pool.size }, layout.max_pool)
      # **シンボル表は全 irep ぶんをまとめた 1 本です。** 1 つの irep が
      # 全部を使うこともできます (`OP_EXT2` を実装したので 256 の壁は無い)
      check_limit("シンボル数", list.sum { |i| i.symbols.size }, layout.max_symbols)
      check_undefined_methods(list)
      # **`::` を先に見ます。** 畳めなかった `A::B::L` は「代入が無い」の
      # 形でも引っ掛かりますが (`A::B` を読んでいることになる)、そちらの
      # 文面では何を直せばよいか分かりません
      check_scoped_constants
      check_read_only_variables(list)
      check_features(list)
      check_array_new_sizes
      # メソッド表は ID で引くため、名前の数だけ枠が要る。溢れると表の外を
      # 読み書きしてしまうので、転送する前にここで止める
      check_limit("名前の数", method_ids.size, layout.max_methods)
      # 0 行目はトップレベル (`main`)。クラスメソッドを持つクラスは
      # 特異クラスの行も使うので、そのぶんも数えます
      check_limit("クラスの数", class_numbers.size + singleton_numbers.size + 1,
                  layout.max_classes)
      check_ivars_in_class_methods
      check_limit("文字列定数のワード数", string_constant_words, layout.max_string_words)
      # 汎用グローバル変数 (`$foo` と `@foo`) の枠。**溢れると配列プールに重なり、
      # 配列を壊しながら動きます。** 他の領域と同じく転送する前に止めます
      check_limit("変数の数", general_global_count, layout.max_globals)
      self
    end

# このプログラムが使っている、この機種に無い機能
#
# **設定を見て答えます** (`features`)。全機能の機種では必ず空です。
#
# 見るのは **命令と組み込みメソッドの名前**で、どちらもバイトコードに
# 残るのでソースを読み直す必要はありません。
#
# **メソッドは機能に帰着させません。** `length` は配列もハッシュも文字列も
# 使うので、どの型のつもりで書いたかはバイトコードから決まりません。
# 名前をそのまま挙げます。
def unsupported_features(ireps = irep_entries.map { |e| e[:irep] })
  return [] if features.all?

  used = Set.new
  ireps.each do |irep|
    Disassembler.new(irep).disassemble.each do |inst|
      used << inst[:name]
      next unless CALL_OPCODES.include?(inst[:name])

      name = irep.symbols[inst[:operands][1].to_i]
      used << :"method:#{name}" if name
    end
  end

  # 命令は 1 つの機能のものなので、何を使ったか言い切れる
  parts = features.disabled.select do |feature|
    Features::OPCODES.fetch(feature, []).any? { |op| used.include?(op) }
  end.map { |f| Features::EXAMPLES.fetch(f) }
  methods = features.removed_methods.select { |m| used.include?(:"method:#{m}") }
  parts << "外した型のメソッド (#{methods.join(', ')})" unless methods.empty?
  parts
end

# 外した機能を使っていないか
#
# **実機で「未知のオペコード」にはしません。** 転送してから止まるのでは
# 気づくのが遅すぎます。機能を外した機種 (MELSEC Q など) に、その機能を
# 使ったプログラムを送ろうとしたら、ここで止めます。
    # 畳めなかった `::` の形
    #
    # **`C::LIMIT` は通ります。** `MrbParser` が `OP_GETCONST` の 1 つの名前
    # (`"C::LIMIT"`) に畳むので、ここに来るのは**相手のクラスがコンパイル時に
    # 決まらなかったもの**だけです。
    #
    # | 書き方 | |
    # |---|---|
    # | `C::LIMIT` | 畳める |
    # | `A::B::LIMIT` | **畳めない** (入れ子のクラスは未対応) |
    # | `k = C; k::LIMIT` | **畳めない** (レジスタの中身は実行時に決まる) |
    #
    # **実行時の「未知のオペコード 31」で気づくのは遅すぎます。**
    # `Array.new(20)` のように大きさが書いてあれば、転送する前に止める
    #
    # **実行時にも止まります** (`ERROR=10`)。ここで見るのは、定数なら
    # PLC へ送る前に分かるからです。**変数の大きさは見えません。**
    def check_array_new_sizes
      ArrayNewSizes.scan(irep_entries.map { |entry| entry[:irep] }).each do |found|
        next if found[:size] >= 0 && found[:size] <= layout.max_array_len

        form = found[:block] ? "Array.new(#{found[:size]}) { }" : "Array.new(#{found[:size]})"
        raise CodegenError,
              "#{form} は 1 スロットに収まりません。" \
              "この機種の上限は #{layout.max_array_len} 要素です"
      end
    end

    def check_scoped_constants
      names = symbol_operands_of(%i[OP_GETMCNST OP_SETMCNST]).uniq
      return if names.empty?

      raise CodegenError,
            "#{names.join(' / ')} を読む相手のクラスが決まりません。" \
            "**`C::LIMIT` のように、クラスの名前を直接書いてください。** " \
            "入れ子のクラス (`A::B::LIMIT`) と変数ごしの `k::LIMIT` は" \
            "対応していません (doc/roadmap.md)"
    end

def check_features(ireps)
  parts = unsupported_features(ireps)
  return if parts.empty?

  raise FeatureError,
        "この機種では#{parts.join(' と ')}を使えません。" \
        "**プログラム容量が足りないため設定で外しています** " \
        "(#{features.disabled.join(' / ')} が無効。faruby.yml の features)。" \
        "doc/melsec.md"
end

    # **1 つの irep が持てる名前に別の上限はありません。**
    #
    # mruby は 256 個目の名前から前置命令 `OP_EXT2` を出してオペランドを
    # 2 バイトにします (実測: `$v256 = 256` から)。VM が旗を見て 2 バイト目を
    # 読むようにしたので (`tools/opcode_table.rb` の 0x67、
    # `MemoryLayout::OFFSET_EXT2`)、**残るのはシンボル表の大きさだけ**です。
    #
    # **`OP_EXT1` / `OP_EXT3` は実装していません。** あちらが広げる a は
    # レジスタ番号で、`max_regs` を超える形は faRuby では作れないためです。

    # メソッド呼び出しの命令。どれもオペランド b がメソッド名
    CALL_OPCODES = %i[OP_SEND OP_SSEND OP_SENDB OP_SSENDB].freeze

    # 定数 (クラス) を指す命令。どれもオペランド b がクラス名
    # **クラス名は `OP_CLASS` だけから集めます。**
    #
    # 以前は `OP_GETCONST` も見ていました。定数の読みも `OP_GETCONST` なので、
    # **`FOO = 7` の `FOO` がクラスとして登録され、`$DM0 = FOO` が 7 ではなく
    # クラス番号の 1 を書いていました** (エラーも出ません)。
    #
    # faRuby にクラスを外から持ち込む経路はなく、クラスは必ず同じプログラムの
    # `class X` で定義されるので、定義の命令だけ見れば足ります。
    CLASS_OPCODES = %i[OP_CLASS].freeze

    # 定数が出てくる命令
CONST_OPCODES = %i[OP_GETCONST OP_SETCONST].freeze

# ブロックを渡さない呼び出し。恒等ブロックが要るかを探すのに使う
PLAIN_SEND_OPCODES = %i[OP_SEND OP_SSEND].freeze

# ブロック無しで呼べる述語の名前
PREDICATE_NAMES =
  BUILTIN_METHODS.select { |_, (code, _)| PREDICATE_METHODS.include?(code) }
                 .keys.freeze

# 恒等ブロックのレジスタ数。R[0] (レシーバ) と R[1] (要素) で足りる
IDENTITY_BLOCK_NREGS = 2

# `OP_RETURN` のオペコード。恒等ブロックの中身を組み立てるのに使う
OP_RETURN_CODE =
  OpcodeTable::MRUBY_OPCODES.find { |_, (name, _)| name == :OP_RETURN }.first

# 読み書きのメソッドを組み立てるのに使う命令
#
# **ホストで irep を合成します** (`attr_accessor`)。恒等ブロックと同じ手です。
OP_ENTER_CODE =
  OpcodeTable::MRUBY_OPCODES.find { |_, (name, _)| name == :OP_ENTER }.first
OP_GETIV_CODE =
  OpcodeTable::MRUBY_OPCODES.find { |_, (name, _)| name == :OP_GETIV }.first
OP_SETIV_CODE =
  OpcodeTable::MRUBY_OPCODES.find { |_, (name, _)| name == :OP_SETIV }.first
OP_NOP_CODE =
  OpcodeTable::MRUBY_OPCODES.find { |_, (name, _)| name == :OP_NOP }.first

# `attr_*` が作るメソッドの種類
ATTR_METHODS = {
  "attr_accessor" => %i[reader writer],
  "attr_reader"   => %i[reader],
  "attr_writer"   => %i[writer],
}.freeze

# 合成するメソッドのレジスタ数。R[0] (self) と R[1] (値) で足りる
ACCESSOR_NREGS = 2

# 引数 1 個の `OP_ENTER` (aspec = 0x040000 の上位バイト)
ASPEC_ONE_REQUIRED = 4

    # プログラムに出てくるクラス名 => クラス番号
    #
    # **クラスはコンパイル時に分かります。** `OP_CLASS` のオペランドから名前を
    # 集め、出てきた順に 1 から番号を振ります。
    # **0 番はトップレベル (`main`)** で、上位の `def` もそこに入ります。
    def class_numbers
      @class_numbers ||= symbol_operands_of(CLASS_OPCODES).each_with_object({}) do |name, acc|
        acc[name] ||= acc.size + 1
      end
    end

    # 利用者の定数の名前
    #
    # **クラス名を引いた残りです。** `OP_GETCONST` はクラスの参照にも定数の
    # 読みにも出るので、`class X` で定義された名前を除いて分けます。
    # `FARUBY_` で始まるものは設定なので別扱いです。
    #
    # **入れ子は見ません。** `C::LIMIT` (`OP_GETMCNST`) は未対応で、
    # 名前は 1 つの空間を分け合います。2 つのクラスが同じ名前の定数を
    # 持つと同じ枠になります (doc/roadmap.md)。
    # **組み込みクラスの名前は外します** (`Array` / `Hash`)。外さないと
    # 未代入の値スロットになり、`Array.new` が型違いで止まります
    def constant_names
      @constant_names ||=
        (symbol_operands_of(CONST_OPCODES).uniq - class_numbers.keys -
         BUILTIN_CLASSES.keys)
        .reject { |name| name.start_with?(SETTING_PREFIX) }
    end

    # その命令のシンボルオペランドを全 irep から集める
    #
    # **見るのは木だけです。** 合成した irep (`attr_accessor` の読み書き) は
    # クラス名も定数も持たないので足しても何も増えません。**`irep_entries` を
    # 見ると再入します** — あちらは合成のために `class_of_irep` を呼びます
    def symbol_operands_of(opcodes)
      tree_entries.flat_map { |entry|
        Disassembler.new(entry[:irep]).disassemble.filter_map do |inst|
          next unless opcodes.include?(inst[:name])

          entry[:irep].symbols[inst[:operands][1].to_i]
        end
      }.compact
    end

    # クラスメソッドの中のインスタンス変数を断る
    #
    # **クラスメソッドの中では self がクラスです。** `@n` は「クラスの
    # インスタンス変数」になりますが、faRuby の `@n` はオブジェクトの
    # スロットを引くので置き場所がありません。黙って main の変数を
    # 読み書きしてしまうため、転送する前に止めます。
    def check_ivars_in_class_methods
      bad = irep_entries.each_with_index.flat_map { |entry, index|
        next [] unless singleton_class_numbers.include?(class_of_irep[index])

        Disassembler.new(entry[:irep]).disassemble.filter_map do |inst|
          next unless IVAR_OPCODES.include?(inst[:name])

          entry[:irep].symbols[inst[:operands][1].to_i]
        end
      }.compact.uniq
      return if bad.empty?

      raise CodegenError,
            "クラスメソッドの中では #{bad.map { |n| "@#{n}" }.join(' ')} を使えません。" \
            "**self がクラスなので、置き場所がありません。** " \
            "クラスの外に出すか、インスタンスメソッドにしてください"
    end

    # 呼んでいるのに `def` がどこにも無いメソッド
    #
    # **実行すれば必ずエラー 3 になります。** メソッド表の枠は名前ごとに
    # 作りますが、中身を入れるのは `OP_DEF` なので、定義が無ければ
    # 「まだ def が実行されていない」のまま止まります。綴り間違いが
    # 実機まで届かないよう、ここで止めます。
    #
    # **条件付きの `def` は通します。** どこか 1 つでも `OP_DEF` の相手に
    # なっていれば、実行時に定義されるかどうかは分かりません。見るのは
    # 「どの irep にも無い」ことだけなので、見逃しはあっても誤検出はありません。
    def check_undefined_methods(ireps)
      # **`attr_accessor` が作る名前も定義済みです。** `OP_DEF` は出ませんが、
      # ホストがメソッド表へ登録します
      defined_names = accessors.map { |a| a[:method] }
      called = {}
      ireps.each_with_index do |irep, index|
        Disassembler.new(irep).disassemble.each do |inst|
          # **オペランド b を名前として読めるのはこの命令だけ。** ほかの
          # 命令では飛び先や即値が入っていて、引くと別の名前に当たる
          next unless inst[:name] == :OP_DEF || CALL_OPCODES.include?(inst[:name])

          name = irep.symbols[inst[:operands][1].to_i]
          next unless name

          defined_names << name if inst[:name] == :OP_DEF
          # **`attr_*` はホストが受け持ちます。** 呼び出しは転送のときに NOP へ
          # 潰すので、定義を探す相手ではありません
          next if ATTR_METHODS.key?(name)

          called[name] ||= index unless inst[:name] == :OP_DEF || BUILTIN_METHODS.key?(name)
        end
      end

      missing = called.keys - defined_names
      return if missing.empty?

      # **ファイルを読もうとしている呼び出しは先に見ます。** 「`def` が
      # どこにもありません」では何を直せばよいか分かりません
      check_load_methods(missing)

      raise CodegenError,
            "定義されていないメソッドを呼んでいます (#{missing.join(', ')})。" \
            "**`def` がどこにもありません。** 綴りを確かめてください " \
            "(実行すると ERROR=3 で止まります)"
    end

    # ファイルを読み込もうとしている呼び出し
    #
    # **mruby に `require` はありません。** mrbc は通してしまうので、ここまで
    # 来て「定義されていないメソッド」になります。分け方そのものは用意して
    # あるので、文面で案内します (tools/source_set.rb)
    LOAD_METHODS = %w[require require_relative load].freeze

    def check_load_methods(missing)
      found = missing & LOAD_METHODS
      return if found.empty?

      raise CodegenError,
            "#{found.join(' / ')} は使えません。" \
            "**mruby にファイルの読み込みはありません。** 分けたファイルは" \
            "プログラムの先頭の `# library:` 行に並べてください " \
            "(README.md の「プログラムを分ける」)"
    end

    # 変数の読み書きの命令。どれもオペランド b が名前
    #
    # `@foo` (OP_GETIV / OP_SETIV) と `$foo` (OP_GETGV / OP_SETGV) は同じ枠を
    # 分け合うので、読み書きもまとめて数えます。
    #
    # **定数も入れています** (`OP_GETCONST` / `OP_SETCONST`)。クラス名も
    # 設定定数も同じ命令で来ますが、**汎用グローバルの枠を取ったものだけ**を
    # 見るので混ざりません。クラスの中で定義した定数を外から素の名前で
    # 読んでいるプログラムが、ここで止まります。
    READ_OPCODES  = %i[OP_GETGV OP_GETIV OP_GETCONST].freeze
    WRITE_OPCODES = %i[OP_SETGV OP_SETIV OP_SETCONST].freeze

    # 読むだけで、どこにも代入が無い変数
    #
    # **必ず `nil` です。** 枠は取れるので転送も実行も通り、そこを通る分岐が
    # 黙って成立しなくなります。綴り間違いがこの形で出ます。
    #
    # **見るのは汎用グローバルだけです。** デバイス (`$DM100`)・割り付けた名前・
    # faRuby が用意する名前 (`$FARUBY_TICKS`) は読むだけで正しいので外します。
    #
    # **条件付きの代入は通します。** `OP_SETGV` / `OP_SETIV` の相手に 1 度でも
    # なっていれば、そこを通るかどうかは実行時にしか分かりません。
    def check_read_only_variables(ireps)
      general = device_mappings.select { |m| m[:general] }.map { |m| m[:symbol] }.to_set
      read = {}
      written = []
      ireps.each do |irep|
        Disassembler.new(irep).disassemble.each do |inst|
          reading = READ_OPCODES.include?(inst[:name])
          next unless reading || WRITE_OPCODES.include?(inst[:name])

          name = irep.symbols[inst[:operands][1].to_i]
          next unless name && general.include?(name)

          reading ? read[name] ||= true : written << name
        end
      end

      missing = read.keys - written
      return if missing.empty?

      raise CodegenError,
            "代入されていない変数を読んでいます (#{missing.join(', ')})。" \
            "**どこにも代入がないので必ず nil になります。** 綴りを確かめて" \
            "ください (デバイスや割り付けた名前なら読むだけで構いません)" +
            scope_hint(missing, written)
    end

    # クラスの中にある同じ名前の定数を教える
    #
    # **`C` の中で定義した定数は `C::LIMIT` で読みます。** 名前が 1 つの
    # 空間だったころは素の `LIMIT` で読めていたので、古いプログラムは
    # 「代入が無い」の形でここに来ます。綴り間違いと区別が付くように、
    # 候補があるときだけ添えます。
    def scope_hint(missing, written)
      hints = missing.filter_map do |name|
        inside = written.grep(/::#{Regexp.escape(name)}\z/).uniq
        "#{name} なら #{inside.join(' / ')}" unless inside.empty?
      end
      return "" if hints.empty?

      "。**クラスの中で定義した定数は `クラス::定数` で読みます** " \
        "(#{hints.join('、')})"
    end

    # `new` が引く initialize の名前 ID。定義されていなければ 0
    #
    # **名前の ID は出会った順なので定数になりません。** VM が実行時に
    # 引けるよう、load のときに VM 状態へ 1 ワード書いておきます。
    def init_method_id = method_ids.fetch("initialize", 0)

    # irep の番号 => その irep が属するクラスの番号
    #
    # **ホストは木をたどれるので、実行時に探す必要がありません。** クラス本体は
    # `OP_EXEC` が指す子 irep で、メソッドの本体はその子です。`OP_CLASS` が
    # どのレジスタにどのクラスを置いたかを覚えておけば、`OP_EXEC` の相手が
    # どのクラスの本体かが分かります。
    #
    # 子の通し番号は `first_child + 親から見た子の番号` で引けます (irep は
    # 階層ごとに並べてあるため)。
    def class_of_irep
      @class_of_irep ||= begin
        owner = { 0 => CLASS_MAIN }
        @singleton_numbers = {}
        tree_entries.each_with_index do |entry, index|
          in_register = {}
          procs = {}
          Disassembler.new(entry[:irep]).disassemble.each do |inst|
            a, b = inst[:operands]
            case inst[:name]
            when :OP_CLASS, :OP_GETCONST
              name = entry[:irep].symbols[b.to_i]
              in_register[a] = class_numbers[name] if name
            when :OP_LOADSELF, :OP_TCLASS
              # self。クラス本体ではそのクラス、トップレベルでは main
              in_register[a] = owner[index] if owner.key?(index)
            when :OP_SCLASS
              # **特異クラス。`def self.` と `class << self` がここを通ります。**
              # クラスメソッドは別の行に入るので、番号を 1 つ起こします
              in_register[a] = singleton_number_for(in_register[a] || CLASS_MAIN)
            when :OP_EXEC
              # クラス本体 (`class << self` の中身もここ)
              body = entry[:first_child] + b.to_i
              owner[body] = in_register[a] if in_register[a]
            when :OP_METHOD
              # メソッドの本体は、それを定義している irep と同じクラス
              child = entry[:first_child] + b.to_i
              procs[a] = child
              owner[child] = owner[index] if owner.key?(index)
            when :OP_DEF
              # **定義先は R[a]。** 特異クラスなら本体もそのクラスのものです
              child = procs[a.to_i + 1]
              owner[child] = in_register[a] if child && in_register[a]
            end
          end
        end
        owner
      end
    end

    # クラス番号 => 特異クラスの番号
    #
    # **クラスメソッドはメソッド表の別の行に入れます。** `Counter#limit` と
    # `Counter.limit` は別のメソッドなので、同じ行には置けません。番号は
    # クラスと同じ通し番号から取るので、`max_classes` を分け合います。
    def singleton_numbers
      class_of_irep   # 走査のときに振る
      @singleton_numbers
    end

    # クラス番号に特異クラスの番号を 1 つ起こす (main は 0 行目のまま)
    #
    # **main の特異クラスは main です。** トップレベルの `def self.foo` は
    # `def foo` と同じ 0 行目に入り、`foo` でも `self.foo` でも呼べます。
    def singleton_number_for(class_number)
      return CLASS_MAIN if class_number == CLASS_MAIN

      @singleton_numbers[class_number] ||=
        class_numbers.size + @singleton_numbers.size + 1
    end

    # クラスメソッドの本体 (そこでは self がクラス)
    def singleton_class_numbers = singleton_numbers.values

    # クラス番号 => そのクラスのインスタンス変数の名前 => 何番目か
    #
    # **コンパイル時に決まります。** どの irep がどのクラスのメソッドかが
    # 分かるので、`@n` が「そのクラスの何番目か」も分かります。実行時に
    # 名前を照合する必要がありません。
    def ivar_indexes
      @ivar_indexes ||= begin
        table = {}
        irep_entries.each_with_index do |entry, index|
          number = owner_of_irep(index)
          next if number.nil? || number == CLASS_MAIN

          names = table[number] ||= {}
          Disassembler.new(entry[:irep]).disassemble.each do |inst|
            next unless IVAR_OPCODES.include?(inst[:name])

            name = entry[:irep].symbols[inst[:operands][1].to_i]
            names[name] ||= names.size if name
          end
        end
        table
      end
    end

    # `@n` がそのクラスの何番目か。クラスのメソッドでなければ nil
    def ivar_index(sym, owner)
      return nil if owner.nil? || owner == CLASS_MAIN
      return nil unless sym.start_with?("@") && !sym.start_with?("@@")

      ivar_indexes.dig(owner, sym)
    end

    # インスタンス変数を読み書きする命令
    IVAR_OPCODES = %i[OP_GETIV OP_SETIV].freeze

    # 枠を取った汎用グローバル変数の数
    #
    # 同じ名前は irep をまたいでも同じ枠なので、アドレスで数えます。
    def general_global_count
      device_mappings.select { |m| m[:general] }.map { |m| m[:z_offset] }.uniq.size
    end

    # EM レジスタ初期化用の KV スクリプトを生成
    def generate
      validate!
      lines = []
      lines << "' ======================================="
      lines << "' faRuby VM - Memory Initialization"
      lines << "' Generated by faRuby plc_codegen.rb"
      lines << "' ======================================="
      lines << ""

      lines.concat(generate_vm_state)
      lines << ""
      lines.concat(generate_irep_table)
      lines << ""
      lines.concat(generate_bytecode)
      lines << ""
      lines.concat(generate_pool)
      lines << ""
      lines.concat(generate_strings)
      lines << ""
      lines.concat(generate_device_table)
      lines << ""
      lines.concat(generate_method_table_clear)

      lines.join("\n")
    end

    # 可変領域 (EM) のイメージを Hash で返す
    # { address => value, ... }
    def memory_image
      validate!
      image = {}
      top = irep_entries.first

      # VM 状態
      image[layout.pc_addr] = 0
      image[layout.status_addr] = VM_RUNNING
      image[layout.error_addr] = 0
      image[layout.step_count_addr] = 0
      image[layout.step_count_addr + 1] = 0
      image[layout.steps_per_cycle_addr] = @steps_per_cycle
      image[layout.nlocals_addr] = @irep.nlocals
      image[layout.num_ireps_addr] = irep_entries.size
      image[layout.frame_sp_addr] = 0
      image[layout.array_sp_addr] = 0
      image[layout.call_argc_addr] = 0
      # **転送のときにも落とします。** 立ったままだと最初の命令で b を
      # 2 バイト読み、以降の命令の切れ目が全部ずれます (実機で確認)
      image[layout.ext2_addr] = 0
      # バイト列は変換しない。文字の切れ目を数えるためだけに種別を渡す
      image[layout.str_encoding_addr] = @encoding
      # FARUBY_STR_FILL を書かないプログラムのための既定値
      image[layout.str_fill_addr] = 0
      # `new` が引く initialize の名前 ID。無ければ 0 で、呼ばずに終わる
      image[layout.init_method_id_addr] = init_method_id
      image[layout.reg_base_addr] = layout.offset_of(layout.reg_file_base)
      image[layout.irep_table_addr_addr] = layout.irep_table_base
      image[layout.num_symbols_addr] = irep_entries.sum { |e| e[:irep].symbols.size }

      # メソッド表 (ユーザー定義メソッド ID => 本体の irep 番号)
      # 登録は OP_DEF が実行時に行うため、ここでは未定義で埋める
      layout.method_table_words.times do |i|
        image[layout.method_table_base + i] = METHOD_UNDEFINED
      end

      # **`attr_accessor` の読み書きはここで登録します。** 実行時に定義する
      # 命令が無いためで、リセットはメソッド表を消しません。呼ぶ側が無い
      # 名前には ID が振られないので、そのときは何も書きません
      accessor_entries.each do |entry|
        id = method_ids[entry[:accessor][:method]]
        next unless id

        image[layout.method_table_addr(entry[:accessor][:class_number], id)] =
          entry[:index]
      end
      # 実行はトップレベルの irep から始まる
      current_irep_state(top).each { |addr, value| image[addr] = value }

      # レジスタスタック初期化 (スロット全体を 0 = TT_EMPTY + 値 0)
      layout.max_regs.times do |i|
        slot = layout.reg_slot_addr(i)
        SLOT_WORDS.times { |w| image[slot + w] = 0 }
      end

      # **R[0] はトップレベルの self (main)。**
      #
      # mruby は `OP_LOADSELF` を書かずに R[0] が self である前提で呼び出します。
      # 空のままだとタグが `TT_EMPTY` で、レシーバが self の組み込みメソッド
      # (`loop`) が型検査で弾かれます。自分自身への呼び出しで渡されていくので、
      # ここを self にすればメソッドの中でも self のままになります。
      image[layout.reg_slot_addr(0) + SLOT_TYPE_OFFSET] = TT_OBJECT
      image[layout.reg_slot_addr(0) + SLOT_VALUE_OFFSET] = TT_CANONICAL_VALUE.fetch(TT_OBJECT)

      # 汎用グローバル変数のスロットを 0 初期化する
      device_mappings.select { |m| m[:general] }.each do |m|
        SLOT_WORDS.times { |w| image[m[:z_offset] + w] = 0 }
      end

      image
    end

    # 固定領域 (FM) のイメージを Hash で返す
    #
    # アドレスは FM のもの。ホストから書き込むときは ZF の絶対アドレスに
    # 直す必要があります (layout.fixed_host_addr)。
    def fixed_image
      validate!
      image = {}

      irep_entries.each do |entry|
        irep_table_words(entry).each { |addr, value| image[addr] = value }

        bytecode_bytes(entry).each_with_index do |b, i|
          image[entry[:bytecode_base] + i] = b
        end

        # 定数プール (値スロット: 型タグ + 32ビット値)
        #
        # 未対応の型はスロットを 0 (TT_EMPTY) で埋める。OP_LOADL はタグごと
        # 複製するため、書かずに残すと不定のタグを拾ってしまう。
        entry[:irep].pool.each_with_index do |pool_entry, i|
          value = pool_slot_value(pool_entry)
          addr = entry[:pool_base] + i * SLOT_WORDS + SLOT_VALUE_OFFSET
          image[entry[:pool_base] + i * SLOT_WORDS + SLOT_TYPE_OFFSET] =
            value ? pool_type_tag(pool_entry) : TT_EMPTY
          image[addr]     = value ? value & 0xFFFF : 0
          image[addr + 1] = value ? (value >> 16) & 0xFFFF : 0
        end
      end

      # 文字列定数 (2 バイト 1 ワード、先の文字が上位)
      string_image.each { |addr, word| image[addr] = word }

      # クラス表 (クラス番号 => 特異クラスの番号。0 = クラスメソッドが無い)
      layout.max_classes.times do |number|
        image[layout.class_table_addr(number)] =
          singleton_numbers.fetch(number, CLASS_SINGLETON_NONE)
      end

      # シンボル表
      device_mappings.each do |m|
        image[m[:table_addr] + DEVICE_TABLE_KIND_OFFSET] = m[:kind]
        if m[:kind] == SYMBOL_KIND_METHOD
          image[m[:table_addr]]     = m[:method_code]
          image[m[:table_addr] + 1] = m[:method_id]
          image[m[:table_addr] + 2] = m[:argc]
          next
        end

        if m[:kind] == SYMBOL_KIND_IVAR
          image[m[:table_addr]]     = m[:ivar_index]
          image[m[:table_addr] + 1] = 0
          image[m[:table_addr] + 2] = 0
          next
        end

        if m[:kind] == SYMBOL_KIND_CLASS
          image[m[:table_addr]]     = m[:class_number]
          image[m[:table_addr] + 1] = 0
          image[m[:table_addr] + 2] = 0
          next
        end

        if m[:kind] == SYMBOL_KIND_BUILTIN_CLASS
          image[m[:table_addr]]     = m[:builtin_class]
          image[m[:table_addr] + 1] = 0
          image[m[:table_addr] + 2] = 0
          next
        end

        if m[:kind] == SYMBOL_KIND_SETTING
          image[m[:table_addr]]     = m[:setting]
          image[m[:table_addr] + 1] = 0
          image[m[:table_addr] + 2] = 0
          next
        end

        image[m[:table_addr]]     = m[:device_type]
        image[m[:table_addr] + 1] = m[:z_offset]
        image[m[:table_addr] + 2] = m[:access_type] || ACCESS_BIT
      end

      image
    end

    # IREP テーブル 1 エントリ分の { アドレス => 値 }
    #
    # 位置は FM の絶対アドレス。FM は 0-32767 なので Z にそのまま載る。
    def irep_table_words(entry)
      addr = layout.irep_table_addr(entry[:index])
      {
        addr + MemoryLayout::IREP_BYTECODE     => entry[:bytecode_base],
        addr + MemoryLayout::IREP_BYTECODE_LEN => entry[:irep].ilen,
        addr + MemoryLayout::IREP_POOL         => entry[:pool_base],
        addr + MemoryLayout::IREP_SYMBOLS      => entry[:symbol_base],
        addr + MemoryLayout::IREP_NREGS        => entry[:irep].nregs,
        addr + MemoryLayout::IREP_FIRST_CHILD  => entry[:first_child],
      }
    end

    # 実行中の irep を表す VM 状態の { アドレス => 値 }
    #
    # 命令ごとに IREP テーブルを引くとスキャンタイムが延びるため、
    # 切り替え時にここへ写して使う。位置は FM の絶対アドレス。
    def current_irep_state(entry)
      {
        layout.cur_irep_addr     => entry[:index],
        layout.cur_bytecode_addr => entry[:bytecode_base],
        layout.bytecode_len_addr => entry[:irep].ilen,
        layout.cur_pool_addr     => entry[:pool_base],
        layout.cur_symbols_addr  => entry[:symbol_base],
        layout.nregs_addr        => entry[:irep].nregs,
      }
    end

    # シンボルごとの割り当てを解決する
    #
    # シンボル表は irep ごとに別で、番号も irep ごとに振り直されます。全 irep 分を
    # 1 つの領域に詰め、各 irep の先頭を IREP テーブルに入れます。同じ名前が
    # 複数の irep に現れると別のエントリになりますが、解決結果は同じです。
    #
    # シンボル表にはグローバル変数名とメソッド名が混在します。`$` で始まる
    # ものがグローバル変数で、デバイス名にマッチすれば該当デバイスへ、
    # しなければ ($foo 等) 汎用グローバル領域へ出現順に割り当てます。
    # **同じ名前は irep をまたいでも同じスロットを指します** (Ruby の
    # グローバル変数はどこから見ても同じ変数のため)。
    # それ以外はメソッド名として番号に解決します。
    #
    # z_offset は「値ワード」のアドレス (シンボル表に格納する値)。
    def device_mappings
      @device_mappings ||= begin
        slots = {}
        method_ids = {}
        irep_entries.each_with_index.flat_map do |entry, irep_index|
          # **`@n` の行き先は irep の属するクラスで決まります。**
          # クラスのメソッドならオブジェクトの中、トップレベルなら
          # 今までどおり汎用グローバルのスロットです
          owner = owner_of_irep(irep_index)
          entry[:irep].symbols.each_with_index.map do |sym, idx|
            symbol_mapping(sym, entry[:symbol_base] + idx * DEVICE_TABLE_STRIDE,
                           idx, slots, method_ids, owner)
          end
        end
      end
    end

    # 文字列定数のバイト列 => { offset:, length: }
    #
    # 中身が同じものは 1 つにまとめます。`OP_STRING` は毎回複製するので、
    # 元を共有しても Ruby の意味は変わりません。
    #
    # offset は文字列領域の先頭からのワード数です。1 ワードに 2 バイト、
    # 先の文字が上位バイトで、EM 側と同じ並びにしてあります。
    def string_constants
      @string_constants ||= begin
        table = {}
        words = 0
        irep_entries.each do |entry|
          entry[:irep].pool.each do |pool_entry|
            next unless string_pool_entry?(pool_entry)

            bytes = pool_entry.value.b
            if bytes.bytesize > layout.max_string_bytes
              raise CodegenError,
                    "文字列が長すぎます (#{bytes.bytesize} > #{layout.max_string_bytes} バイト): " \
                    "#{bytes.inspect}"
            end
            next if table.key?(bytes)

            table[bytes] = { offset: words, length: bytes.bytesize }
            words += string_word_count(bytes.bytesize)
          end
        end
        table
      end
    end

    def string_constant_words
      string_constants.sum { |bytes, _| string_word_count(bytes.bytesize) }
    end

    # バイト数からワード数。奇数なら最後のワードの下位バイトは 0 になる
    def string_word_count(bytes) = (bytes + 1) / 2

    def string_pool_entry?(entry) = %i[string short_string].include?(entry.type)

    # 文字列領域の { FM アドレス => ワード }
    #
    # 2 バイトを 1 ワードに詰めます。先のバイトが上位です。
    def string_image
      image = {}
      string_constants.each do |bytes, info|
        string_word_count(bytes.bytesize).times do |i|
          hi = bytes.getbyte(i * 2) || 0
          lo = bytes.getbyte(i * 2 + 1) || 0
          image[layout.string_addr(info[:offset] + i)] = hi * 256 + lo
        end
      end
      image
    end

    # ユーザー定義メソッド名 => ID (1 から)
    # 名前 => 通し番号 (1 から)
    #
    # メソッド表の索引であると同時に、シンボル (:foo) の値でもある。
    def method_ids
      device_mappings
        .select { |m| m[:kind] == SYMBOL_KIND_METHOD }
        .to_h { |m| [m[:symbol], m[:method_id]] }
    end

    # デバイスのシンボル種別
    #
    # 桁付き ($DM100T6) を分けておくと、`OP_GETGV` が種別を 1 回見るだけで
    # 済みます。デバイス族は添字でアドレスを決めるので、桁が付いていても
    # 族のままです (幅は参照値に詰めて渡す)。
    def device_symbol_kind(parsed)
      return SYMBOL_KIND_FAMILY if parsed[:family]

      access = parsed[:access_type]
      return SYMBOL_KIND_STR_DEVICE if access && access >= VmConstants::ACCESS_STR

      SYMBOL_KIND_VALUE
    end

    # シンボル 1 つ分の割り当て
    #   slots      汎用グローバルの名前 => アドレス
    #   method_ids ユーザー定義メソッド名 => ID
    def symbol_mapping(sym, table_addr, idx, slots, method_ids, owner = CLASS_MAIN)
      parsed = parse_device_symbol(sym) || device_syntax.parse_family(sym)
      if sym == TICKS_SYMBOL
        # 経過時間。**普通のデバイス読みに落とします**
        #
        # 置き場所は VM 状態の中ですが、そこも可変領域のデバイスなので、
        # 32 ビット符号付きで読む指定を付ければ既存の経路がそのまま通ります。
        # 種別を増やすと `OP_GETGV` の振り分けに 1 比較増えるため、命令の
        # 費用を上げずに済むこちらを採りました。
        { symbol: sym, index: idx, table_addr: table_addr, general: false,
          kind: SYMBOL_KIND_VALUE,
          device_type: DEVICE_TYPE_EM, device_name: layout.device_name,
          address: layout.ticks_addr.to_s, z_offset: layout.ticks_addr,
          access_type: ACCESS_L, bit: false, family: false }
      elsif (period = CLOCK_SYMBOLS.key(sym))
        # クロックパルス。**汎用グローバルと同じ値スロットです**
        #
        # 生成スクリプトがスキャンごとにタグごと書いているので、読み出しは
        # 既存の `SYMBOL_KIND_GLOBAL` の経路に任せれば真偽値になります。
        # 場所だけが汎用グローバルの領域ではなく VM 状態の中です。
        slot_addr = layout.clock_slot_addr(period)
        { symbol: sym, index: idx, table_addr: table_addr, general: false,
          kind: SYMBOL_KIND_GLOBAL,
          device_type: DEVICE_TYPE_EM, device_name: layout.device_name,
          address: slot_addr.to_s, z_offset: slot_addr,
          access_type: ACCESS_L, bit: false, family: false }
      elsif parsed
        { symbol: sym, index: idx, table_addr: table_addr, general: false,
          kind: device_symbol_kind(parsed),
          device_type: parsed[:device_type], device_name: parsed[:device_name],
          address: parsed[:address], z_offset: parsed[:z_offset],
          access_type: parsed[:access_type], bit: parsed[:bit],
          family: parsed[:family] || false }
      elsif sym.start_with?("@@")
        # **クラス変数はクラスごとに 1 枠です。** `@@n` の場所は名前ではなく
        # 「どのクラスの `@@n` か」で決まるので、クラス番号を付けた名前で枠を
        # 取ります。`C` の `@@n` と `D` の `@@n` は別の変数です。
        #
        # **継承が無いので遡る探索は要りません。** 命令も `OP_GETGV` /
        # `OP_SETGV` の枝に落ちるだけで、VM に足すものはありません。
        #
        # **トップレベルの `@@n` は止めます。** Ruby は 3.0 以降エラーに
        # しますが mruby は通すので、ここで弾かないと **faRuby でだけ動く
        # プログラム**が書けてしまいます。
        if owner == CLASS_MAIN
          raise CodegenError,
                "#{sym} をトップレベルでは使えません " \
                "(Ruby もエラーにします)。クラスの中でなら使えます"
        end

        general_global_entry(sym, "#{owner}:#{sym}", table_addr, idx, slots)
      elsif sym.start_with?("@") || sym.start_with?("$")
        # **`$FARUBY_` で始まる名前は faRuby の予約です。** 表に無いものは
        # 書き間違いなので、ここで止めます。通してしまうと普通のグローバル
        # 変数になり、いつまでも 0 を返す変数ができるだけで気づけません。
        # 設定定数 (`FARUBY_` で始まる定数) と同じ扱いです
        if sym.start_with?("$#{SETTING_PREFIX}") && !RESERVED_GLOBALS.include?(sym)
          raise CodegenError,
                "#{sym} は faRuby のグローバル変数ではありません " \
                "(#{RESERVED_GLOBALS.join(', ')})"
        end

        # 汎用グローバル変数とインスタンス変数は Ruby の値をそのまま持つ。
        # **アドレスは値スロットの先頭**で、VM が型タグごと写す。幅は使わない
        #
        # **`@foo` が同じ枠で足りるのは self が 1 つしか無いから**です。
        # クラスが無いので、トップレベルもメソッドの中もブロックの中も self は
        # `main` で、Ruby でもトップレベルの `@foo` は `main` のインスタンス
        # 変数です。名前ごとに 1 枠で正しく、近似ではありません。
        index = ivar_index(sym, owner)
        if index
          # クラスのインスタンス変数。**オブジェクトごとに別の場所**
          next_entry = { symbol: sym, index: idx, table_addr: table_addr,
                         general: false, kind: SYMBOL_KIND_IVAR, ivar_index: index }
          return next_entry
        end

        general_global_entry(sym, sym, table_addr, idx, slots)
      elsif sym.start_with?(SETTING_PREFIX)
        # faRuby の設定定数。OP_SETCONST が VM 状態へ書く
        #
        # 接頭辞で始まって表に無い名前は書き間違いなので、ここで止める。
        # 実行してから気づくより早い
        setting = SETTING_NAMES[sym] or
          raise CodegenError,
                "#{sym} は faRuby の設定ではありません " \
                "(#{SETTING_NAMES.keys.join(', ')})"
        { symbol: sym, index: idx, table_addr: table_addr, general: false,
          kind: SYMBOL_KIND_SETTING, setting: setting }
      elsif BUILTIN_CLASSES.key?(sym)
        # 組み込みクラス (`Array` / `Hash`)。**番号を置くだけです**
        #
        # 利用者のクラスと別のタグにするので、メソッド表の行も持ちません。
        # `new` の中で作るものが違うだけです
        { symbol: sym, index: idx, table_addr: table_addr, general: false,
          kind: SYMBOL_KIND_BUILTIN_CLASS,
          builtin_class: BUILTIN_CLASSES[sym] }
      elsif class_numbers.key?(sym)
        # クラス名。**実行時に作らないので番号を置くだけです**
        #
        # 名前だけではメソッド名とも定数とも区別が付かないため、
        # **`OP_CLASS` のオペランドに出てきたか**で決めています。
        { symbol: sym, index: idx, table_addr: table_addr, general: false,
          kind: SYMBOL_KIND_CLASS, class_number: class_numbers[sym] }
      elsif constant_names.include?(sym)
        # 利用者の定数。**汎用グローバルと同じ値スロットです**
        #
        # `OP_GETCONST` / `OP_SETCONST` が種別で振り分けるので、置き場は
        # `$foo` と同じで足ります。**枠も `$foo` や `@foo` と同じ 300 個**を
        # 分け合います (`memory.max_globals`)。
        general_global_entry(sym, sym, table_addr, idx, slots)
      else
        code, argc = BUILTIN_METHODS.fetch(sym, [METHOD_NONE, 0])
        # **すべての名前**に 1 から通し番号を振る。シンボル表は irep ごとに
        # 別なので、番号を挟まないと同じ名前が同じものに行き着かない。
        #
        # 用途が 2 つある。メソッド表の索引と、シンボルの値 (:foo) である。
        # 組み込みメソッド名を飛ばすと :each のようなシンボルが 0 になって
        # しまうため、組み込みかどうかに関わらず振る。VM が組み込みを見分ける
        # のはメソッド番号 (1 ワード目) で、ID (2 ワード目) ではない
        id = (method_ids[sym] ||= method_ids.size + 1)
        { symbol: sym, index: idx, table_addr: table_addr, general: false,
          kind: SYMBOL_KIND_METHOD, method_code: code, argc: argc, method_id: id }
      end
    end

    private

    # 汎用グローバルの枠を 1 つ取る
    #
    # **名前と枠の鍵を分けています。** `$foo` と定数は名前そのままですが、
    # クラス変数は `0:@@n` のようにクラス番号を付けた鍵で取ります。
    # シンボル表に載るのは `symbol` の方 (表示と突き合わせのため) です。
    def general_global_entry(sym, key, table_addr, idx, slots)
      slot_addr = (slots[key] ||= layout.general_global_slot_addr(slots.size))
      { symbol: sym, index: idx, table_addr: table_addr, general: true,
        kind: SYMBOL_KIND_GLOBAL,
        device_type: DEVICE_TYPE_EM, device_name: layout.device_name,
        address: slot_addr.to_s, z_offset: slot_addr,
        access_type: ACCESS_L, bit: false }
    end

    def check_limit(label, actual, limit)
      return if actual <= limit

      raise CodegenError, "#{label}が上限を超えています (#{actual} > #{limit})"
    end

    # 階層ごとに並べ、領域内の位置を先頭から詰めて決める
    def build_irep_entries
      entries = tree_entries.dup

      # **読み書きのメソッドは木の後ろに足します** (`attr_accessor`)。
      # 恒等ブロックより前です — あちらは「最後」が約束なので
      entries.concat(accessor_entries)

      # **恒等ブロックは最後に足します。** VM は `num_ireps - 1` で引くので、
      # 位置が約束です (test_constants.rb が最後であることを確かめています)
      if blockless_predicate?
        entries << { irep: identity_block_irep, first_child: entries.size + 1 }
      end

      bytecode = pool = symbols = 0
      entries.each_with_index do |entry, i|
        entry[:index]         = i
        entry[:bytecode_base] = layout.bytecode_base + bytecode
        entry[:pool_base]     = layout.pool_base + pool * SLOT_WORDS
        entry[:symbol_base]   = layout.device_table_base + symbols * DEVICE_TABLE_STRIDE
        bytecode += entry[:irep].ilen
        pool     += entry[:irep].pool.size
        symbols  += entry[:irep].symbols.size
      end
      entries
    end

    # irep の木。**合成したものを含みません**
    #
    # **持ち主 (`class_of_irep`) はここだけを見ます。** 合成した irep は
    # 後ろに足すので、木の番号は動きません。
    def tree_entries
      @tree_entries ||= begin
        entries = [{ irep: @irep }]
        index = 0
        while index < entries.size
          entries[index][:first_child] = entries.size
          entries.concat(entries[index][:irep].children.map { |child| { irep: child } })
          index += 1
        end
        entries
      end
    end

    # ブロック無しの述語 (`a.all?`) を呼んでいるか
    #
    # **ブロック付き (`OP_SENDB`) は数えません。** 恒等ブロックが要るのは
    # ブロックを書かなかったときだけです。irep を 1 枠使うので、使って
    # いないプログラムには出しません (`max_ireps` は 16)。
    def blockless_predicate?(irep = @irep)
      found = Disassembler.new(irep).disassemble.any? do |inst|
        next false unless PLAIN_SEND_OPCODES.include?(inst[:name])

        PREDICATE_NAMES.include?(irep.symbols[inst[:operands][1].to_i])
      end
      found || irep.children.any? { |child| blockless_predicate?(child) }
    end

    # `attr_accessor` が作る読み書きのメソッド
    #
    # **ホストで合成します。** Ruby では「メソッドを定義するメソッド」ですが、
    # コンパイル時に形が見えるので実行時に作る必要がありません。
    #
    #   OP_LOADSYM R[2] = :n
    #   OP_SSEND   R[1] = self.attr_accessor(1 args)
    #
    # 読み手は `OP_ENTER` + `OP_GETIV` + `OP_RETURN` の 9 バイトです。
    # 登録はメソッド表へ**転送のときに書きます** (`memory_image`) —
    # リセットが消すのはレジスタと汎用グローバルだけなので残ります。
    def accessors
      @accessors ||= tree_entries.each_with_index.flat_map { |entry, index|
        found = attr_calls(entry[:irep])
        next [] if found.empty?

        # **潰す範囲は覚えるだけです。** irep は呼ぶ側と共有しているので
        # 書き換えません (同じ irep で 2 回 `PlcCodegen` を作ると、2 回目に
        # 見つからなくなります)
        attr_nops[index] = found.map { |f| f[2] }

        owner = class_of_irep[index] || CLASS_MAIN
        if singleton_class_numbers.include?(owner)
          raise CodegenError,
                "クラスメソッドの中では attr_accessor を使えません。" \
                "**self がクラスなので `@` の置き場所がありません**"
        end

        found.flat_map do |name, kinds|
          kinds.map do |kind|
            { class_number: owner, ivar: "@#{name}", kind: kind,
              method: kind == :reader ? name : "#{name}=" }
          end
        end
      }
    end

    # 合成した読み書きのメソッドの irep エントリ
    def accessor_entries
      @accessor_entries ||= accessors.each_with_index.map do |accessor, i|
        irep = accessor_irep(accessor)
        { irep: irep, first_child: tree_entries.size + i + 1, accessor: accessor }
      end
    end

    # irep の持ち主。**合成した irep はその場で持ち主が決まっています**
    def owner_of_irep(index)
      irep_entries[index][:accessor]&.fetch(:class_number) || class_of_irep[index]
    end

    # `attr_*` の呼び出しを見つけ、**見つけたものは NOP に潰す**
    #
    # 潰さないと実行時に「そんなメソッドは無い」で止まります。長さは変えない
    # ので、飛び先も irep の大きさもそのままです。
    def attr_calls(irep)
      bytes = irep.instructions.bytes   # 末尾の範囲を出すのに使う
      loaded = {}
      found = []
      instructions = Disassembler.new(irep).disassemble
      instructions.each_with_index do |inst, i|
        a, b, c = inst[:operands]
        if inst[:name] == :OP_LOADSYM
          loaded[a.to_i] = irep.symbols[b.to_i]
          next
        end
        next unless PLAIN_SEND_OPCODES.include?(inst[:name])

        kinds = ATTR_METHODS[irep.symbols[b.to_i]] or next
        names = (1..c.to_i).map { |k| loaded[a.to_i + k] }
        if names.empty? || names.any?(&:nil?)
          raise CodegenError,
                "#{irep.symbols[b.to_i]} にはシンボルを直に書いてください " \
                "(`attr_accessor :name`)。変数や文字列は読めません"
        end

        finish = instructions[i + 1] ? instructions[i + 1][:offset] : bytes.size
        names.each { |name| found << [name, kinds, inst[:offset]...finish] }
      end
      found
    end

    # irep の番号 => NOP に潰すバイトの範囲
    def attr_nops = @attr_nops ||= {}

    # 転送するバイト列。**`attr_*` の呼び出しをここで潰します**
    #
    # 潰さないと実行時に「そんなメソッドは無い」で止まります。長さは変えない
    # ので、飛び先も irep の大きさもそのままです。
    def bytecode_bytes(entry)
      bytes = entry[:irep].instructions.bytes
      (attr_nops[entry[:index]] || []).each do |range|
        range.each { |pc| bytes[pc] = OP_NOP_CODE }
      end
      bytes
    end

    # 読み手か書き手の irep を 1 つ組み立てる
    #
    # **シンボル表には `@n` だけが入ります。** 何番目のインスタンス変数かは
    # `device_mappings` が持ち主のクラスから解決します。
    def accessor_irep(accessor)
      irep = Irep.new
      irep.nlocals = ACCESSOR_NREGS
      irep.nregs   = ACCESSOR_NREGS
      body =
        if accessor[:kind] == :reader
          [OP_ENTER_CODE, 0, 0, 0, OP_GETIV_CODE, 1, 0, OP_RETURN_CODE, 1]
        else
          [OP_ENTER_CODE, ASPEC_ONE_REQUIRED, 0, 0, OP_SETIV_CODE, 1, 0,
           OP_RETURN_CODE, 1]
        end
      irep.ilen = body.size
      irep.instructions = body.pack("C*")
      irep.add_symbol(accessor[:ivar])
      irep
    end

    # 中身をそのまま返すブロック。`a.all?` を `a.all? { |x| x }` にする
    #
    # **`OP_RETURN R[1]` の 2 バイトだけです。** 反復は窓をずらした後の
    # R[1] に要素を置くので、それを返せばブロックの値になります。判定は
    # ブロック付きと同じ `predicate_decision` が受け持ちます。
    def identity_block_irep
      irep = Irep.new
      irep.nlocals = IDENTITY_BLOCK_NREGS
      irep.nregs   = IDENTITY_BLOCK_NREGS
      irep.ilen    = 2
      irep.instructions = [OP_RETURN_CODE, 1].pack("C*")
      irep
    end

    # プールエントリの型タグを返す
    def pool_type_tag(entry)
      case entry.type
      when :int32, :int64          then TT_INTEGER
      when :float                  then TT_FLOAT
      when :string, :short_string  then TT_STRING
      else                              TT_EMPTY
      end
    end

    # プールエントリの 32ビット値を返す (未対応の型は nil)
    #
    # 実数は IEEE754 単精度のビット列として格納します。PLC 側は値ワードを
    # .F で読むため、ビット列がそのまま実数として解釈されます。
    def pool_slot_value(entry)
      case entry.type
      when :int32 then entry.value
      when :int64 then entry.value & 0xFFFFFFFF  # 下位32ビットのみ使用
      when :float then float_bits(entry.value)
      when :string, :short_string
        # 文字列そのものは値スロットに入らないので、位置と長さだけを入れる。
        # 下位ワードが文字列領域の先頭からのワード数、上位ワードがバイト数
        info = string_constants.fetch(entry.value.b)
        info[:offset] | (info[:length] << 16)
      end
    end

    # 倍精度の Ruby Float を単精度のビット列にする
    def float_bits(value) = [value].pack("e").unpack1("V")

    def generate_vm_state
      top = irep_entries.first
      lines = []
      lines << "' --- VM State ---"
      lines << "#{layout.device(layout.pc_addr)} = 0           ' PC = 0"
      lines << "#{layout.device(layout.status_addr)} = #{VM_RUNNING}           ' STATUS = running"
      lines << "#{layout.device(layout.error_addr)} = 0           ' ERROR = none"
      lines << "#{layout.device_long(layout.step_count_addr)} = 0     ' STEP_COUNT = 0"
      lines << "#{layout.device(layout.steps_per_cycle_addr)} = #{@steps_per_cycle}          ' STEPS_PER_CYCLE"
      lines << "#{layout.device(layout.nlocals_addr)} = #{@irep.nlocals}          ' NLOCALS"
      lines << "#{layout.device(layout.reset_req_addr)} = 0          ' RESET_REQ = off"
      lines << "#{layout.device(layout.num_ireps_addr)} = #{irep_entries.size}          ' NUM_IREPS"
      lines << "#{layout.device(layout.frame_sp_addr)} = 0          ' FRAME_SP = トップレベル"
      lines << "#{layout.device(layout.array_sp_addr)} = 0          ' ARRAY_SP = プールの先頭"
      lines << "#{layout.device(layout.str_encoding_addr)} = #{@encoding}          ' STR_ENCODING"
      lines << "#{layout.device(layout.str_fill_addr)} = 0          ' STR_FILL"
      lines << "#{layout.device(layout.init_method_id_addr)} = #{init_method_id}" \
               "          ' initialize の名前 ID"
      lines << "#{layout.device(layout.reg_base_addr)} = #{layout.offset_of(layout.reg_file_base)}" \
               "          ' REG_BASE"
      lines << ""
      lines << "' --- Current IREP (実行はトップレベルの irep から始まる) ---"
      lines.concat(current_irep_state(top).map { |addr, value| "#{layout.device(addr)} = #{value}" })
      lines << ""
      lines << "' --- Clear Register Stack (#{SLOT_WORDS} words/slot) ---"
      lines << "FOR Z1 = #{layout.reg_file_base} TO #{layout.reg_slot_addr(layout.max_regs) - 1}"
      lines << "    #{layout.device_name}0:Z1 = 0"
      lines << "NEXT"
      lines
    end

    # IREP テーブル。バイトコード・定数プール・シンボル表の位置を irep ごとに持つ
    def generate_irep_table
      lines = ["' --- IREP Table (#{irep_entries.size} ireps) ---"]
      irep_entries.each do |entry|
        lines << "' irep #{entry[:index]}: ilen=#{entry[:irep].ilen} " \
                 "pool=#{entry[:irep].pool.size} syms=#{entry[:irep].symbols.size} " \
                 "nregs=#{entry[:irep].nregs} children=#{entry[:irep].children.size}"
        lines.concat(irep_table_words(entry).map { |addr, value| "#{layout.fixed_device(addr)} = #{value}" })
      end
      lines
    end

    def generate_bytecode
      lines = []
      irep_entries.each do |entry|
        lines << "' --- Bytecode: irep #{entry[:index]} (#{entry[:irep].ilen} bytes) ---"
        entry[:irep].instructions.each_byte.each_with_index do |b, i|
          lines << "#{layout.fixed_device(entry[:bytecode_base] + i)} = #{b}"
        end
      end
      lines
    end

    def generate_pool
      lines = []
      irep_entries.each do |entry|
        next if entry[:irep].pool.empty?

        lines << "' --- Constant Pool: irep #{entry[:index]} (#{entry[:irep].pool.size} entries) ---"
        entry[:irep].pool.each_with_index do |pool_entry, i|
          lines.concat(pool_entry_lines(entry, pool_entry, i))
        end
      end
      lines
    end

    def pool_entry_lines(entry, pool_entry, index)
      slot = entry[:pool_base] + index * SLOT_WORDS
      type_addr  = layout.fixed_device(slot + SLOT_TYPE_OFFSET)
      value_addr = slot + SLOT_VALUE_OFFSET
      label = "Pool[#{index}]"

      case pool_entry.type
      when :int32, :int64
        ["#{type_addr} = #{TT_INTEGER}    ' #{label} type=integer",
         "#{layout.fixed_device_long(value_addr)} = #{pool_entry.value}    ' #{label}"]
      when :float
        bits = float_bits(pool_entry.value)
        ["#{type_addr} = #{TT_FLOAT}    ' #{label} type=float",
         "#{layout.fixed_device(value_addr)} = #{bits & 0xFFFF}    ' #{label} = #{pool_entry.value} (IEEE754 下位)",
         "#{layout.fixed_device(value_addr + 1)} = #{(bits >> 16) & 0xFFFF}    " \
         "' #{label} = #{pool_entry.value} (IEEE754 上位)"]
      when :string, :short_string
        info = string_constants.fetch(pool_entry.value.b)
        ["#{type_addr} = #{TT_STRING}    ' #{label} type=string",
         "#{layout.fixed_device(value_addr)} = #{info[:offset]}    ' #{label} 文字列領域の位置",
         "#{layout.fixed_device(value_addr + 1)} = #{info[:length]}    ' #{label} バイト数"]
      else
        ["' #{label} = #{pool_entry} (type #{pool_entry.type} - not supported)"]
      end
    end

    # 文字列定数の領域。2 バイトを 1 ワードに詰め、先の文字を上位に置く
    def generate_strings
      return [] if string_constants.empty?

      lines = ["' --- String Constants (#{string_constants.size} 個, " \
               "#{string_constant_words} ワード) ---"]
      string_constants.each do |bytes, info|
        label = bytes.inspect
        string_word_count(bytes.bytesize).times do |i|
          word = (bytes.getbyte(i * 2) || 0) * 256 + (bytes.getbyte(i * 2 + 1) || 0)
          lines << "#{layout.fixed_device(layout.string_addr(info[:offset] + i))} = #{word}" \
                   "    ' #{label} +#{i}"
        end
      end
      lines
    end

    def generate_device_table
      symbol_count = irep_entries.sum { |e| e[:irep].symbols.size }
      return [] if symbol_count.zero?

      lines = []
      lines << "' --- Symbol Table (#{symbol_count} symbols, #{irep_entries.size} ireps) ---"
      lines << "#{layout.device(layout.num_symbols_addr)} = #{symbol_count}    ' NUM_SYMBOLS"

      mappings = device_mappings
      mappings.each do |m|
        table_addr = m[:table_addr]
        if m[:kind] == SYMBOL_KIND_METHOD
          lines.concat(method_table_lines(m))
          next
        end

        if m[:kind] == SYMBOL_KIND_CLASS
          lines.concat(class_table_lines(m))
          next
        end

        if m[:kind] == SYMBOL_KIND_BUILTIN_CLASS
          lines.concat(builtin_class_table_lines(m))
          next
        end

        if m[:kind] == SYMBOL_KIND_IVAR
          lines.concat(ivar_table_lines(m))
          next
        end

        kind = ACCESS_NAMES[m[:access_type] || ACCESS_BIT]
        if m[:general]
          lines << "#{layout.fixed_device(table_addr)} = #{DEVICE_TYPE_EM}    ' #{m[:symbol]} type=EM (auto)"
          lines << "#{layout.fixed_device(table_addr + 1)} = #{m[:z_offset]}    ' #{m[:symbol]} -> #{layout.device(m[:z_offset])}"
        else
          lines << "#{layout.fixed_device(table_addr)} = #{m[:device_type]}    ' #{m[:symbol]} type=#{device_syntax.type_name(m[:device_type])}"
          lines << "#{layout.fixed_device(table_addr + 1)} = #{m[:z_offset]}    ' #{m[:symbol]} Z offset"
        end
        lines << "#{layout.fixed_device(table_addr + 2)} = #{m[:access_type] || ACCESS_BIT}    ' #{m[:symbol]} access=#{kind}"
        family_note = m[:family] ? "デバイス族 (添字でアドレスを決める)" : "-"
        lines << "#{layout.fixed_device(table_addr + DEVICE_TABLE_KIND_OFFSET)} = #{m[:kind]}    " \
                 "' #{m[:symbol]} #{family_note}"
      end

      lines.concat(generate_general_global_clear(mappings))
      lines
    end

    # インスタンス変数のエントリ。1 ワード目が「何番目か」
    def ivar_table_lines(mapping)
      addr = mapping[:table_addr]
      [
        "#{layout.fixed_device(addr)} = #{mapping[:ivar_index]}    ' #{mapping[:symbol]} 何番目か",
        "#{layout.fixed_device(addr + 1)} = 0",
        "#{layout.fixed_device(addr + 2)} = 0",
        "#{layout.fixed_device(addr + DEVICE_TABLE_KIND_OFFSET)} = #{SYMBOL_KIND_IVAR}    " \
        "' #{mapping[:symbol]} インスタンス変数",
      ]
    end

    # クラス名のエントリ。1 ワード目がクラス番号 (メソッド表の行)
    def class_table_lines(mapping)
      addr = mapping[:table_addr]
      [
        "#{layout.fixed_device(addr)} = #{mapping[:class_number]}    ' #{mapping[:symbol]} クラス番号",
        "#{layout.fixed_device(addr + 1)} = 0",
        "#{layout.fixed_device(addr + 2)} = 0",
        "#{layout.fixed_device(addr + DEVICE_TABLE_KIND_OFFSET)} = #{SYMBOL_KIND_CLASS}    " \
        "' #{mapping[:symbol]} クラス名",
      ]
    end

    # 組み込みクラスのエントリ。1 ワード目が BUILTIN_CLASS_*
    def builtin_class_table_lines(mapping)
      addr = mapping[:table_addr]
      [
        "#{layout.fixed_device(addr)} = #{mapping[:builtin_class]}    " \
        "' #{mapping[:symbol]} 組み込みクラス番号",
        "#{layout.fixed_device(addr + 1)} = 0",
        "#{layout.fixed_device(addr + 2)} = 0",
        "#{layout.fixed_device(addr + DEVICE_TABLE_KIND_OFFSET)} = " \
        "#{SYMBOL_KIND_BUILTIN_CLASS}    ' #{mapping[:symbol]} 組み込みクラス",
      ]
    end

    # メソッド名のエントリ。VM は名前ではなく番号で振り分ける
    def method_table_lines(mapping)
      addr = mapping[:table_addr]
      note = mapping[:method_code] == METHOD_NONE ? "ユーザー定義" : "組み込みメソッド"
      [
        "#{layout.fixed_device(addr)} = #{mapping[:method_code]}    ' #{mapping[:symbol]} #{note}",
        "#{layout.fixed_device(addr + 1)} = #{mapping[:method_id]}    ' #{mapping[:symbol]} ユーザー定義ID",
        "#{layout.fixed_device(addr + 2)} = #{mapping[:argc]}    ' #{mapping[:symbol]} 引数の数",
        "#{layout.fixed_device(addr + DEVICE_TABLE_KIND_OFFSET)} = #{SYMBOL_KIND_METHOD}    ' #{mapping[:symbol]} メソッド名",
      ]
    end

    # メソッド表を未定義で埋める。登録は OP_DEF が実行時に行う
    def generate_method_table_clear
      ["' --- Clear Method Table (#{layout.max_classes} classes x #{layout.max_methods}) ---",
       "FOR Z1 = #{layout.method_table_base} TO #{layout.method_table_base + layout.method_table_words - 1}",
       "    #{layout.device_name}0:Z1 = #{METHOD_UNDEFINED}",
       "NEXT"]
    end

    # 汎用グローバル変数のスロットを 0 初期化する
    # (memory_image と同じ初期化を KV スクリプト側でも行う)
    def generate_general_global_clear(mappings)
      # 同じ名前が複数の irep に現れると同じスロットを指すため重複する
      slots = mappings.select { |m| m[:general] }.map { |m| m[:z_offset] }.uniq
      return [] if slots.empty?

      # 汎用グローバルは汎用グローバル領域の先頭から連続して割り当てられる
      first = slots.min
      last  = slots.max + SLOT_WORDS - 1

      ["",
       "' --- Clear General Globals (#{slots.size} slots × #{SLOT_WORDS} words) ---",
       "FOR Z1 = #{first} TO #{last}",
       "    EM0:Z1 = 0",
       "NEXT"]
    end
    def parse_device_symbol(sym) = device_syntax.parse_symbol(sym)

    # シンボル名 ($DM100, $DM100L) からデバイス情報をパース
    # address:     元のアドレス (PLC アダプタ通信用)
    # z_offset:    Z レジスタ用オフセット (マッピングテーブル・シミュレータ用)
    # access_type: ACCESS_* (ビットデバイスは nil)
    def self.parse_device_symbol(sym, syntax = DeviceSyntax.keyence) = syntax.parse_symbol(sym)

    # デバイス名 (DM100, DM100L, $ なし) からデバイス情報をパース
    def self.parse_device_name(name, syntax = DeviceSyntax.keyence) = syntax.parse_name(name)

    # デバイス族 ($DM, $DML, $MR 等) をパースする。該当しなければ nil
    def self.parse_device_family(sym, syntax = DeviceSyntax.keyence) = syntax.parse_family(sym)

    # ソースの文字コードを決める (マジックコメント。無ければ UTF-8)
    #
    # **mrbc はマジックコメントを見ていません。** 定数プールにはソースの
    # バイト列がそのまま入るため、読むのは faRuby の仕事です。読んでも
    # バイト列は変換せず、種別だけを VM へ渡して `length` と `[]` に使います。
    def self.detect_encoding(source)
      head = source.b.each_line.first(2).join
      m = head.match(/^#.*?\b(?:en)?coding\s*[:=]\s*([\w-]+)/i)
      return VmConstants::ENCODING_UTF8 unless m

      VmConstants::ENCODING_NAMES[m[1].downcase] or
        raise CodegenError,
              "対応していない文字コードです: #{m[1]} " \
              "(#{VmConstants::ENCODING_NAMES.keys.join(', ')})"
    end

    # タイマ・カウンタは実数を扱えない (KV Studio の変換が通らない)。
  end
end

# コマンドラインから実行した場合
if __FILE__ == $0
  require_relative "mrb_parser"

  if ARGV.empty?
    puts "Usage: ruby plc_codegen.rb <file.mrb>"
    exit 1
  end

  data = File.binread(ARGV[0])
  parser = FaRuby::MrbParser.new(data).parse
  codegen = FaRuby::PlcCodegen.new(parser.irep)
  puts codegen.generate
end
