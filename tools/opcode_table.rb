# frozen_string_literal: true

# オペコード定義表 (唯一の情報源)
#
# ここに書いた命令定義から以下すべてが導かれます。
#   - plc/keyence/KV-5000/vm_*.kvs (KvsEmitter が KV スクリプトを生成)
#   - plc/keyence/KV-X500/vm_*.st  (方言を StDialect に差し替えたもの)
#   - simulator/kv_vm_simulator.rb (SimVm が同じ定義を実行)
#   - tools/disasm.rb              (MRUBY_OPCODES を参照)
#
# 命令の追加・変更はこのファイルだけを直し、`rake vm_core` で再生成します。
#
# ## 命令本体の書き方
#
# body は「バックエンド」を1つ受け取ります。バックエンドは2種類あり、
# 同じ記述をそれぞれ別の方法で解釈します。
#
#   KvsEmitter (tools/kvs_generator.rb) : KV スクリプトの文字列を組み立てる
#   SimVm      (simulator/sim_vm.rb)    : EM メモリ上で実際に実行する
#
# したがって body には **PLC 機種固有の名前を書かないでください**。
# デバイス名・インデックスレジスタ・型サフィックスはバックエンドの管轄です。
#
#   悪い例: vm.line "EM16 = EM8"
#   良い例: vm.set_reg(:a, vm.sign_extend(vm.operand(:b), 8))
#
# test_kvs_generator.rb がこの規約を検証します。
#
# ## バックエンドが提供する操作
#
# 値を返すもの (中身は KV では文字列、シミュレータでは整数):
#   operand(:a/:b/:c)      オペランドの値
#   reg(:a) / reg_next(:a) R[a] / R[a+1]
#   pool(:b)               Pool[b]
#   const(n)               即値
#   sign_extend(v, bits)   符号拡張
#   compose32(hi, lo)      上位/下位ワードから32ビット値
#   negate(v)              符号反転
#   binop(:add/:sub/:mul, lhs, rhs)
#   cmp(:eq/:ne, lhs, rhs) 条件
#
# 動作するもの:
#   set_reg(:a, value)
#   set_reg_bool(:a, :lt, lhs, rhs)      R[a] = (lhs < rhs) ? 1 : 0
#   set_reg_div(:a, lhs, rhs, code)      0除算はエラー停止
#   load_global_into_reg(:a, :b)         R[a] = global[symbols[b]]
#   store_reg_into_global(:b, :a)        global[symbols[b]] = R[a]
#   normalize_signed16(:b)               オペランドを符号付き16ビットとして解釈
#   jump_relative(:b)                    PC += オペランド
#   vm_finish / vm_error(code)
#   if_(cond) { ... }
#   note(text)                           生成コードへのコメント

module FaRuby
  module OpcodeTable
    # mruby 3.x の全オペコード: コード => [名前, 命令形式]
    # 逆アセンブラは未実装の命令も表示するため、実装済みの命令より広い集合です。
    MRUBY_OPCODES = {
      0x00 => [:OP_NOP,        :Z],
      0x01 => [:OP_MOVE,       :BB],
      0x02 => [:OP_LOADL,      :BB],
      0x03 => [:OP_LOADI,      :BB],
      0x04 => [:OP_LOADINEG,   :BB],
      0x05 => [:OP_LOADI__1,   :B],
      0x06 => [:OP_LOADI_0,    :B],
      0x07 => [:OP_LOADI_1,    :B],
      0x08 => [:OP_LOADI_2,    :B],
      0x09 => [:OP_LOADI_3,    :B],
      0x0A => [:OP_LOADI_4,    :B],
      0x0B => [:OP_LOADI_5,    :B],
      0x0C => [:OP_LOADI_6,    :B],
      0x0D => [:OP_LOADI_7,    :B],
      0x0E => [:OP_LOADI16,    :BS],
      0x0F => [:OP_LOADI32,    :BSS],
      0x10 => [:OP_LOADSYM,    :BB],
      0x11 => [:OP_LOADNIL,    :B],
      0x12 => [:OP_LOADSELF,   :B],
      0x13 => [:OP_LOADT,      :B],
      0x14 => [:OP_LOADF,      :B],
      0x15 => [:OP_GETGV,      :BB],
      0x16 => [:OP_SETGV,      :BB],
      0x17 => [:OP_GETSV,      :BB],
      0x18 => [:OP_SETSV,      :BB],
      0x19 => [:OP_GETIV,      :BB],
      0x1A => [:OP_SETIV,      :BB],
      0x1B => [:OP_GETCV,      :BB],
      0x1C => [:OP_SETCV,      :BB],
      0x1D => [:OP_GETCONST,   :BB],
      0x1E => [:OP_SETCONST,   :BB],
      0x1F => [:OP_GETMCNST,   :BB],
      0x20 => [:OP_SETMCNST,   :BB],
      0x21 => [:OP_GETUPVAR,   :BBB],
      0x22 => [:OP_SETUPVAR,   :BBB],
      0x23 => [:OP_GETIDX,     :B],
      0x24 => [:OP_SETIDX,     :B],
      0x25 => [:OP_JMP,        :S],
      0x26 => [:OP_JMPIF,      :BS],
      0x27 => [:OP_JMPNOT,     :BS],
      0x28 => [:OP_JMPNIL,     :BS],
      0x29 => [:OP_JMPUW,      :S],
      0x2A => [:OP_EXCEPT,     :B],
      0x2B => [:OP_RESCUE,     :BB],
      0x2C => [:OP_RAISEIF,    :B],
      0x2D => [:OP_SSEND,      :BBB],
      0x2E => [:OP_SSENDB,     :BBB],
      0x2F => [:OP_SEND,       :BBB],
      0x30 => [:OP_SENDB,      :BBB],
      0x31 => [:OP_CALL,       :Z],
      0x32 => [:OP_SUPER,      :BB],
      0x33 => [:OP_ARGARY,     :BS],
      0x34 => [:OP_ENTER,      :W],
      0x35 => [:OP_KEY_P,      :BB],
      0x36 => [:OP_KEYEND,     :Z],
      0x37 => [:OP_KARG,       :BB],
      0x38 => [:OP_RETURN,     :B],
      0x39 => [:OP_RETURN_BLK, :B],
      0x3A => [:OP_BREAK,      :B],
      0x3B => [:OP_BLKPUSH,    :BS],
      0x3C => [:OP_ADD,        :B],
      0x3D => [:OP_ADDI,       :BB],
      0x3E => [:OP_SUB,        :B],
      0x3F => [:OP_SUBI,       :BB],
      0x40 => [:OP_MUL,        :B],
      0x41 => [:OP_DIV,        :B],
      0x42 => [:OP_EQ,         :B],
      0x43 => [:OP_LT,         :B],
      0x44 => [:OP_LE,         :B],
      0x45 => [:OP_GT,         :B],
      0x46 => [:OP_GE,         :B],
      0x47 => [:OP_ARRAY,      :BB],
      0x48 => [:OP_ARRAY2,     :BBB],
      0x49 => [:OP_ARYCAT,     :B],
      0x4A => [:OP_ARYPUSH,    :BB],
      0x4B => [:OP_ARYSPLAT,   :B],
      0x4C => [:OP_AREF,       :BBB],
      0x4D => [:OP_ASET,       :BBB],
      0x4E => [:OP_APOST,      :BBB],
      0x4F => [:OP_INTERN,     :B],
      0x50 => [:OP_SYMBOL,     :BB],
      0x51 => [:OP_STRING,     :BB],
      0x52 => [:OP_STRCAT,     :B],
      0x53 => [:OP_HASH,       :BB],
      0x54 => [:OP_HASHADD,    :BB],
      0x55 => [:OP_HASHCAT,    :B],
      0x56 => [:OP_LAMBDA,     :BB],
      0x57 => [:OP_BLOCK,      :BB],
      0x58 => [:OP_METHOD,     :BB],
      0x59 => [:OP_RANGE_INC,  :B],
      0x5A => [:OP_RANGE_EXC,  :B],
      0x5B => [:OP_OCLASS,     :B],
      0x5C => [:OP_CLASS,      :BB],
      0x5D => [:OP_MODULE,     :BB],
      0x5E => [:OP_EXEC,       :BB],
      0x5F => [:OP_DEF,        :BB],
      0x60 => [:OP_ALIAS,      :BB],
      0x61 => [:OP_UNDEF,      :B],
      0x62 => [:OP_SCLASS,     :B],
      0x63 => [:OP_TCLASS,     :B],
      0x64 => [:OP_DEBUG,      :BBB],
      0x65 => [:OP_ERR,        :B],
      0x66 => [:OP_EXT1,       :Z],
      0x67 => [:OP_EXT2,       :Z],
      0x68 => [:OP_EXT3,       :Z],
      0x69 => [:OP_STOP,       :Z],
    }.freeze

    # 命令形式 => オペランドのバイト数の並び (1=バイト, 2=16ビットBE, 3=24ビット)
    FORMAT_OPERANDS = {
      Z: [], B: [1], BB: [1, 1], BBB: [1, 1, 1],
      S: [2], BS: [1, 2], BSS: [1, 2, 2], W: [3],
    }.freeze

    # 命令形式 => オペランド部の総バイト数
    FORMAT_SIZES = FORMAT_OPERANDS.transform_values(&:sum).freeze
  end

  # 1 命令の定義。name / format は MRUBY_OPCODES から引くので取り違えが起きない。
  class OpcodeDef
    attr_reader :code, :name, :format, :summary, :body, :enters

    # enters: 前処理だけ実行して、別の命令の枝へ入る
    #
    # **mruby の vm.c と同じ形です。** `OP_SSEND` は `regs[a] = regs[0]` で
    # self をレシーバ位置に置いてから `OP_SEND` へ落ちます。そこを真似ず
    # 別々に書いていたころは、組み込みメソッドの振り分けが**生成コードに
    # 2 度展開**され、KV 全体の 14% を占めていました。
    #
    # 前処理は命令の取り込みで実行します。**オペランドはまだ読めない**ので、
    # 覗くだけで PC は進めません。
    def initialize(code, summary, enters: nil, &body)
      info = OpcodeTable::MRUBY_OPCODES[code]
      raise ArgumentError, format("未知のオペコード 0x%02X", code) unless info

      @code = code
      @name, @format = info
      @summary = summary
      @enters = enters
      @body = body
    end

    # 枝を持つか。前処理だけの命令は持たない
    def branch? = enters.nil?

    def operand_sizes
      OpcodeTable::FORMAT_OPERANDS.fetch(format)
    end

    # 生成コードの見出しコメント (例: "OP_MOVE (BB): R[a] = R[b]")
    def header_comment
      "#{name} (#{format}): #{summary}"
    end
  end

  module OpcodeTable
    module_function

    # 実装済み命令 (コード順)
    def all
      @all ||= build.sort_by(&:code).freeze
    end

    def codes
      all.map(&:code)
    end

    # コード => 定義
    def lookup
      @lookup ||= all.to_h { |op| [op.code, op] }.freeze
    end

    def build
      defs = []

      defs << OpcodeDef.new(0x00, "何もしない") { |_vm| }

      defs << OpcodeDef.new(0x01, "R[a] = R[b]") do |vm|
        vm.move_reg(:a, :b)
      end

      defs << OpcodeDef.new(0x02, "R[a] = Pool[b]") do |vm|
        vm.load_pool(:a, :b)
      end

      # b は符号なし (0-255)。mruby の vm.c は SET_FIXNUM_VALUE(regs[a], b) で、
      # 符号拡張しない。負値は OP_LOADINEG が受け持つ。
      # 符号付きとして扱うと 128 以上が負になり、`while i < 200` が回らない。
      defs << OpcodeDef.new(0x03, "R[a] = b (符号なし)") do |vm|
        vm.set_reg_int(:a, vm.operand(:b))
      end

      defs << OpcodeDef.new(0x04, "R[a] = -b") do |vm|
        vm.set_reg_int(:a, vm.negate(vm.operand(:b)))
      end

      defs << OpcodeDef.new(0x05, "R[a] = -1") do |vm|
        vm.set_reg_int(:a, vm.const(-1))
      end

      # OP_LOADI_0 ~ OP_LOADI_7
      (0..7).each do |n|
        defs << OpcodeDef.new(0x06 + n, "R[a] = #{n}") do |vm|
          vm.set_reg_int(:a, vm.const(n))
        end
      end

      defs << OpcodeDef.new(0x0E, "R[a] = signed16(b)") do |vm|
        vm.set_reg_int(:a, vm.sign_extend(vm.operand(:b), 16))
      end

      defs << OpcodeDef.new(0x0F, "R[a] = (b<<16)+c") do |vm|
        vm.set_reg_int(:a, vm.compose32(vm.operand(:b), vm.operand(:c)))
      end

      defs << OpcodeDef.new(0x11, "R[a] = nil") do |vm|
        vm.set_reg_special(:a, VmConstants::TT_NIL)
      end

      # トップレベルの self は main。オブジェクトは未実装だが、
      # 真偽判定では真になる必要があるためタグだけ付けておく
      # **self は R[0] です。** トップレベルでは main ですが、クラス本体では
      # そのクラス、メソッドの中ではレシーバです。`def self.limit` が
      # `OP_LOADSELF` + `OP_SCLASS` で来るので、ここを main で固定すると
      # クラスメソッドがトップレベルに定義されてしまいます (実機で確認)。
      defs << OpcodeDef.new(0x12, "R[a] = self (R[0])") do |vm|
        vm.load_self(:a)
      end

      defs << OpcodeDef.new(0x13, "R[a] = true") do |vm|
        vm.set_reg_special(:a, VmConstants::TT_TRUE)
      end

      defs << OpcodeDef.new(0x14, "R[a] = false") do |vm|
        vm.set_reg_special(:a, VmConstants::TT_FALSE)
      end

      # R[a] = :name
      #
      # 値はホストが名前ごとに振った通し番号。シンボル表は irep ごとに別なので、
      # オペランドの索引をそのまま値にすると別の irep の同じ名前と等しくならない。
      # 番号を挟むことで OP_EQ の「タグと値の一致」がそのまま使える。
      defs << OpcodeDef.new(0x10, "R[a] = symbols[b] (シンボル)") do |vm|
        vm.load_symbol(:a, :b, UNKNOWN_METHOD_ERROR)
      end

      defs << OpcodeDef.new(0x15, "R[a] = global[symbols[b]]") do |vm|
        vm.load_global_into_reg(:a, :b, HEAP_ERROR)
      end

      defs << OpcodeDef.new(0x16, "global[symbols[b]] = R[a]") do |vm|
        vm.store_reg_into_global(:b, :a)
      end

      # インスタンス変数 (`@foo`)。**枝を持たず、グローバルの枝へ落ちます**
      #
      # `OP_GETGV` と同じ `BB` 形式で、オペランドもやること (シンボル表を引いて
      # 値スロットを写す) も同じです。**self が 1 つしか無いので名前ごとに
      # 1 枠で足り**、ホスト側が `@foo` を汎用グローバルの枠に割り当てます
      # (tools/plc_codegen.rb)。中身を書く必要がないので前処理だけにします。
      #
      # クラスができたら、ここが「self の表を引く」に変わります
      # (doc/instance_vars.md)。**`@` を扱う場所はこの 2 つだけです。**
      defs << OpcodeDef.new(0x19, "R[a] = @名前 (OP_GETGV の枝へ)", enters: 0x15)
      defs << OpcodeDef.new(0x1A, "@名前 = R[a] (OP_SETGV の枝へ)", enters: 0x16)

      # クラス変数も同じ手です。
      #
      # **`@@n` はクラスごとに 1 枠。** 名前ではなく「どのクラスの `@@n` か」で
      # 場所が決まるので、ホスト側がクラス番号を付けた名前で汎用グローバルの枠を
      # 取ります (tools/plc_codegen.rb)。`C` の `@@n` と `D` の `@@n` は別です。
      #
      # **継承が無いので遡る必要がありません。** 親まで探すところが要らない
      # ぶん、インスタンス変数より簡単で、VM には足すものがありません。
      defs << OpcodeDef.new(0x1B, "R[a] = @@名前 (OP_GETGV の枝へ)", enters: 0x15)
      defs << OpcodeDef.new(0x1C, "@@名前 = R[a] (OP_SETGV の枝へ)", enters: 0x16)

      # 添字アクセス。デバイス族 ($DM[100 + i])・配列 (a[0])・ハッシュ・
      # 文字列 (s[0]) が通る。OP_GETIDX / OP_SETIDX は専用命令なので
      # メソッド呼び出しは要らない。
      #
      # 配列の読みは範囲外でも nil で、エラーにしない (Ruby と同じ)。
      # 書きは Ruby なら配列を伸ばすが、容量が固定なので超えたら止まる。
      # 文字列の読みは 1 文字の文字列を作るので、プールを 1 スロット使う。
      defs << OpcodeDef.new(0x23, "R[a] = R[a][R[a+1]] (デバイス・配列・文字列)") do |vm|
        vm.load_device_index(:a, DEVICE_INDEX_ERROR, HEAP_ERROR)
      end

      defs << OpcodeDef.new(0x24, "R[a][R[a+1]] = R[a+2] (デバイス・配列)") do |vm|
        vm.store_device_index(:a, DEVICE_INDEX_ERROR, HEAP_ERROR)
      end

      # --- 配列 ---
      #
      # 実体は固定数のスロットを並べた配列プールに置き、レジスタには
      # スロット番号だけを入れる。スロットは順に渡して返さない。
      # 使い切ったら停止する (回収は行わない)。
      #
      # OP_ARRAY は R[a] が要素の先頭と結果の両方を兼ねるため、
      # 要素を写し終えてから R[a] を書く。
      defs << OpcodeDef.new(0x47, "R[a] = [R[a] .. R[a+b-1]]") do |vm|
        vm.new_array(:a, :a, :b, HEAP_ERROR)
      end

      defs << OpcodeDef.new(0x48, "R[a] = [R[b] .. R[b+c-1]]") do |vm|
        vm.new_array(:a, :b, :c, HEAP_ERROR)
      end

      # --- 文字列 ---
      #
      # OP_STRING は毎回複製する。Ruby の文字列は変更できるので、同じリテラルを
      # 2 回書けば別のものになる。
      defs << OpcodeDef.new(0x51, "R[a] = pool[b] の複製 (文字列)") do |vm|
        vm.new_string(:a, :b, HEAP_ERROR)
      end

      # faRuby の設定 (FARUBY_ で始まる定数) だけを見る。
      # それ以外の定数は利用者のものなので何もしない。
      defs << OpcodeDef.new(0x1E, "定数 symbols[b] = R[a] (設定なら VM 状態へ)") do |vm|
        vm.set_constant(:a, :b)
      end

      # --- ハッシュ ---
      #
      # 実体は配列 2 本 (鍵と値)。専用のプールを作らず、配列のスロットを
      # 2 つ使う。オペランド b は **組の数**で、R[a] から鍵と値が交互に並ぶ。
      defs << OpcodeDef.new(0x53, "R[a] = { R[a] => R[a+1], .. } (b 組)") do |vm|
        vm.new_hash(:a, :b, HEAP_ERROR)
      end

      defs << OpcodeDef.new(0x25, "PC += signed16(a)") do |vm|
        vm.normalize_signed16(:a)
        vm.jump_relative(:a)
      end

      # 真偽判定は型タグで行う。Ruby で偽なのは nil と false だけで、
      # 0 も真になる (値で判定していたころは 0 が偽になっていた)
      defs << OpcodeDef.new(0x26, "if R[a] が真 then PC += signed16(b)") do |vm|
        vm.normalize_signed16(:b)
        vm.if_truthy(:a) { vm.jump_relative(:b) }
      end

      defs << OpcodeDef.new(0x27, "if R[a] が偽 (nil/false) then PC += signed16(b)") do |vm|
        vm.normalize_signed16(:b)
        vm.if_falsy(:a) { vm.jump_relative(:b) }
      end

      defs << OpcodeDef.new(0x28, "if R[a] が nil then PC += signed16(b)") do |vm|
        vm.normalize_signed16(:b)
        vm.if_nil(:a) { vm.jump_relative(:b) }
      end

      # --- クラス ---
      #
      # **クラスは実行時に作りません。** ホストがコンパイル時に番号を振って
      # シンボル表に入れてあるので、OP_CLASS も OP_GETCONST も読んで置くだけ。
      # 本体を走らせる OP_EXEC だけがフレームを積む。

      defs << OpcodeDef.new(0x5C, "R[a] = クラス symbols[b]") do |vm|
        vm.load_class(:a, :b, UNKNOWN_METHOD_ERROR)
      end

      defs << OpcodeDef.new(0x1D, "R[a] = 定数 symbols[b] (クラス名か利用者の定数)") do |vm|
        vm.load_constant(:a, :b, UNKNOWN_METHOD_ERROR)
      end

      # クラス本体を R[a] を self として実行する
      #
      # **メソッド呼び出しと同じ経路。** レジスタ窓を R[a] までずらすので、
      # 本体から見た R[0] が R[a] (そのクラス) になり、中の OP_TCLASS が
      # それを読む。
      defs << OpcodeDef.new(0x5E, "クラス本体 (子 irep b) を R[a] を self として実行") do |vm|
        vm.exec_class_body(:a, :b, IREP_INDEX_ERROR, CALL_DEPTH_ERROR)
      end

      # --- メソッドの定義 ---
      #
      # def は OP_TCLASS + OP_METHOD + OP_DEF の3命令になる。
      # 定義先は self で、クラス本体ではそのクラス、トップレベルでは main。

      defs << OpcodeDef.new(0x63, "R[a] = 定義先クラス (self。トップレベルは main)") do |vm|
        vm.target_class(:a)
      end

      # クラスメソッド (`def self.limit` / `class << self`)
      #
      # **特異クラスはホストが番号を振ってあります。** 実行時に作らないので、
      # クラス表を 1 回引いて置き換えるだけ。この後の `OP_DEF` は特異クラスの
      # 行に入り、`Counter.limit` はその行を引く。
      defs << OpcodeDef.new(0x62, "R[a] = R[a] の特異クラス (クラスメソッドの定義先)") do |vm|
        vm.singleton_class_of(:a, UNKNOWN_METHOD_ERROR)
      end

      defs << OpcodeDef.new(0x58, "R[a] = 子 irep b への参照") do |vm|
        vm.load_child_irep(:a, :b, IREP_INDEX_ERROR)
      end

      # --- ブロックと上位の変数 ---
      #
      # ブロックはメソッドと違い、外側のローカル変数を読み書きする。
      # そのため本体の irep だけでなく定義元のフレームも覚えておく。

      defs << OpcodeDef.new(0x57, "R[a] = 子 irep b から作ったブロック") do |vm|
        vm.load_block(:a, :b, IREP_INDEX_ERROR)
      end

      # オペランド c は遡る段数。0 なら 1 つ外側
      defs << OpcodeDef.new(0x21, "R[a] = 外側 c 段の R[b]") do |vm|
        vm.load_upvar(:a, :b, :c, UPVAR_ERROR)
      end

      defs << OpcodeDef.new(0x22, "外側 c 段の R[b] = R[a]") do |vm|
        vm.store_upvar(:a, :b, :c, UPVAR_ERROR)
      end

      # ブロック付きの呼び出し。times / upto だけが受け付ける。
      #
      # OP_SENDB は呼び出しの仕組みでしかなく、繰り返すのは times の側。
      # VM は再帰できないため、反復はフレームの状態として持つ。
      defs << OpcodeDef.new(0x30, "R[a].symbols[b](R[a+1]..) { ブロック }") do |vm|
        vm.send_block_method(:a, :b, :c, UNKNOWN_METHOD_ERROR, METHOD_TYPE_ERROR,
                             BLOCK_ERROR, CALL_DEPTH_ERROR, HEAP_ERROR)
      end

      # ブロックの中の break。反復を打ち切り、値を呼び出し全体の値にする
      defs << OpcodeDef.new(0x3A, "反復を打ち切って R[a] を返す") do |vm|
        vm.break_from_block(:a, BLOCK_ERROR)
      end

      defs << OpcodeDef.new(0x5F, "メソッド表に symbols[b] = R[a+1] を登録") do |vm|
        vm.define_method(:a, :b, UNKNOWN_METHOD_ERROR)
      end

      # レシーバを書かない呼び出し (foo(1) や再帰) はこちら。
      #
      # **mruby と同じく、self をレシーバ位置に置いてから OP_SEND へ落ちます。**
      # 別々に書いていたころは組み込みメソッドの振り分けが 2 度展開され、
      # KV 全体の 14% を占めていました。
      defs << OpcodeDef.new(0x2D, "self をレシーバ位置に置いて OP_SEND へ",
                            enters: 0x2F) do |vm|
        vm.move_self_to_receiver(:a)
      end

      # `loop { }` はこれになります。`3.times` の OP_SENDB とは別命令で、
      # レシーバを書かない呼び出しだけがここを通ります。
      defs << OpcodeDef.new(0x2E, "self をレシーバ位置に置いて OP_SENDB へ",
                            enters: 0x30) do |vm|
        vm.move_self_to_receiver(:a)
      end

      # メソッド本体の入口。引数の数を定義と突き合わせる
      defs << OpcodeDef.new(0x34, "引数の数を検査し、残りのレジスタを空にする") do |vm|
        vm.enter_method(:a, ARGUMENT_ERROR)
      end

      # メソッドの呼び出し。組み込みならフレームを積まずその場で計算し、
      # ユーザー定義ならフレームを積んで本体へ移ります。
      # 引数は R[a+1] から連続して並び、結果は R[a] に返る。
      # メソッド名はホスト側で番号に解決してシンボル表に載せてある。
      #
      # オペランド c は引数の数そのものではない。下位4ビットが位置引数、
      # 上位4ビットがキーワード引数の数で、15 は配列やハッシュにまとめて
      # 渡す印 (mruby の CALL_MAXARGS)。普通の呼び出しでは引数の数と一致
      # するためそのまま比べており、スプラットやキーワード付きは弾かれる。
      defs << OpcodeDef.new(0x2F, "R[a] = R[a].symbols[b](R[a+1]..)") do |vm|
        vm.send_method(:a, :b, :c, UNKNOWN_METHOD_ERROR, METHOD_TYPE_ERROR,
                       DIVIDE_BY_ZERO_ERROR, HEAP_ERROR, CALL_DEPTH_ERROR)
      end

      # メソッドの中なら呼び出し元へ戻り、トップレベルなら VM 停止。
      # 呼ばれた側の R[0] は呼んだ側の R[a] と同じ場所なので、
      # R[b] を R[0] へ写せば戻り値のコピーは要らない。
      defs << OpcodeDef.new(0x38, "R[b] を返して呼び出し元へ (トップレベルでは VM 停止)") do |vm|
        vm.return_from_method(:a)
      end

      # 二項算術: R[a] = R[a] <op> R[a+1]
      #
      # 両オペランドの型で振り分ける。実数が絡めば実数演算になり、
      # 整数どうしなら整数演算のまま (32ビット整数は単精度に収まらないため)。
      # 足し算だけは文字列の連結も見る。判定は整数どうしの枝の中に置く
      defs << OpcodeDef.new(0x3C, "R[a] = R[a] + R[a+1]") do |vm|
        vm.set_reg_add(:a, HEAP_ERROR)
      end

      # 式展開 ("x#{s}y") が出す。継ぎ足す先をそのまま伸ばす
      defs << OpcodeDef.new(0x52, "R[a] = R[a] + R[a+1] (文字列を継ぎ足す)") do |vm|
        vm.concat_string(:a, METHOD_TYPE_ERROR, HEAP_ERROR)
      end

      defs << OpcodeDef.new(0x3E, "R[a] = R[a] #{OPERATOR_TEXT[:sub]} R[a+1]") do |vm|
        vm.set_reg_arith(:a, :sub)
      end

      # **文字列の `*` もここです** (`"ab" * 3`)。mruby は型にかかわらず
      # `OP_MUL` を出すので、`OP_ADD` の継ぎ足しと同じく中で型を見ます。
      defs << OpcodeDef.new(0x40, "R[a] = R[a] #{OPERATOR_TEXT[:mul]} R[a+1] (文字列なら繰り返し)") do |vm|
        vm.set_reg_mul(:a, METHOD_TYPE_ERROR, HEAP_ERROR)
      end

      # 即値算術: R[a] = R[a] <op> b (b は常に整数)
      { 0x3D => :add, 0x3F => :sub }.each do |code, op|
        defs << OpcodeDef.new(code, "R[a] = R[a] #{OPERATOR_TEXT[op]} b") do |vm|
          vm.set_reg_arith(:a, op, immediate: :b)
        end
      end

      defs << OpcodeDef.new(0x41, "R[a] = R[a] / R[a+1]") do |vm|
        vm.set_reg_div(:a, DIVIDE_BY_ZERO_ERROR)
      end

      # 等値比較は型も見る (nil == false は偽、1 == 1.0 は真)
      defs << OpcodeDef.new(0x42, "R[a] = (R[a] == R[a+1]) ? true : false") do |vm|
        vm.set_reg_eq(:a)
      end

      # 大小比較: 数値は型が違っても値で比べる
      { 0x43 => :lt, 0x44 => :le, 0x45 => :gt, 0x46 => :ge }.each do |code, op|
        defs << OpcodeDef.new(code, "R[a] = (R[a] #{OPERATOR_TEXT[op]} R[a+1]) ? true : false") do |vm|
          vm.set_reg_cmp(:a, op)
        end
      end

      # 次の命令のオペランド b を 2 バイトで読む
      #
      # **mruby は b が 255 を超えるとこれを前に置きます** (実測: 256 個目の
      # 名前から)。旗を立てるだけで、取り込みが次の命令で見ます。
      #
      # **`OP_EXT1` / `OP_EXT3` は実装しません。** あちらが広げる a は
      # レジスタ番号で、`max_regs` (既定 80) を超える形は faRuby では
      # 作れないためです。来たら「未知のオペコード」で止まります。
      defs << OpcodeDef.new(0x67, "次の命令のオペランド b を 2 バイトで読む") do |vm|
        vm.set_ext2
      end

      defs << OpcodeDef.new(0x69, "VM 停止") do |vm|
        vm.vm_finish
      end

      defs
    end

    # 0 除算のエラーコード
    DIVIDE_BY_ZERO_ERROR = 1

    # 添字アクセスのエラーコード
    # デバイス参照以外への添字、または範囲外のアドレス
    DEVICE_INDEX_ERROR = 2

    # 未対応のメソッド呼び出し。引数の数が合わない場合も含む
    UNKNOWN_METHOD_ERROR = 3

    # メソッドのレシーバまたは引数の型が扱えない
    METHOD_TYPE_ERROR = 4

    # 呼び出しが深すぎる (フレームまたはレジスタが足りない)
    # PLC はメモリが固定なので、深さの上限を決めてエラーにするしかない
    CALL_DEPTH_ERROR = 5

    # 引数の数または形が扱えない (省略可能引数・可変長・キーワードは未対応)
    ARGUMENT_ERROR = 6

    # OP_METHOD / OP_BLOCK が指す子 irep が無い
    IREP_INDEX_ERROR = 7

    # 上位の変数に届かない (指定された段数だけ遡れなかった)
    UPVAR_ERROR = 8

    # ブロックの扱いが不正
    # ブロックでない値を渡した、反復の外で break した、など
    BLOCK_ERROR = 9

    # 配列の領域が足りない
    # プールのスロットを使い切った、または要素数が 1 スロットの容量を超えた。
    # 回収を持たないため、ループの中で作り続けるとここで止まる
    HEAP_ERROR = 10

    # 見出しコメントに使う演算子の表記
    OPERATOR_TEXT = {
      add: "+", sub: "-", mul: "*", div: "/",
      eq: "=", ne: "<>", lt: "<", le: "<=", gt: ">", ge: ">=",
    }.freeze
  end
end
