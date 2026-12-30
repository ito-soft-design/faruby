# frozen_string_literal: true

# KV スクリプト生成器
#
# tools/opcode_table.rb の定義から機種ごとのスクリプトを生成します。
#   plc/keyence/KV-5000/vm_*.kvs      KV スクリプト
#   plc/keyence/KV-X500/vm_*.st       ST
# 再生成は `rake vm_core`。
#
# KvsEmitter は「記号バックエンド」です。命令定義の body を実行すると、
# 値の代わりに KV スクリプトの式文字列を返し、副作用としてコード行を出力します。
# 同じ body を SimVm (simulator/sim_vm.rb) に渡すと実際に計算が行われます。
#
# デバイス構文のイディオムはすべてこのファイルに集約されています。
# 「型サフィックスはデバイス側に付ける (EM0.L:Z1)」という規則も
# ここだけで守れば全命令に反映されます。

require_relative "vm_constants"
require_relative "dialect"
require_relative "features"
require_relative "devices"
require_relative "memory_layout"
require_relative "opcode_table"

module FaRuby
  class KvsEmitter
    include VmConstants

    # 生成コードの字下げ 1 段ぶん
    #
    # **KV Studio は 1 スクリプト 264,144 文字までです。** 入れ子が 12 段まで
    # あるため、4 文字刻みだと空白だけで 20 万文字を占めて上限を超えました。
    # 2 文字なら構造は読めて、半分に収まります。
    INDENT = "  "

    # オペランドの並び (格納先アドレスは配置から決まる)
    OPERAND_NAMES = %i[a b c].freeze

    # インデックスレジスタの割り当て
    # Z1 = 主オペランド (通常は代入先の R[a])、Z2 = 副オペランド
    # Z3-Z8 はバイトコードフェッチとデバイステーブル参照が使う
    # Z9 = 実行中インスタンスのブロック先頭
    # **本体は tools/devices.rb にあります。** 割り当ても使う本数も
    # デバイスの指し方の一部なので、そちらを 1 つの出どころにしています。
    # ここに挙げたものだけを使うことを test_kvs_generator.rb が検証します。
    Z_PRIMARY   = KvDevices::Z_PRIMARY
    Z_SECONDARY = KvDevices::Z_SECONDARY
    Z_INSTANCE  = KvDevices::Z_INSTANCE
    Z_VALUE     = KvDevices::Z_VALUE
    USED_Z      = KvDevices::USED_Z

    # アクセス幅の分岐順。最後 (.S) が ELSE になる
    ACCESS_BRANCHES = [[ACCESS_L, "L"], [ACCESS_U, "U"], [ACCESS_D, "D"], [ACCESS_F, "F"]].freeze
    ACCESS_DEFAULT_SUFFIX = "S"

    # デバイスのアドレスを載せるインデックスレジスタ
    #
    # **Ruby プログラムが指した先です** (`$DM100` の 100)。生成コードは
    # 種別を Z5、幅を Z8、アドレスをここに載せてから分岐します。
    Z_DEVICE = 6

    # 書き込む値の見え方
    #
    #   value  幅の付いた 1 つの式で書けるとき (KV)
    #   long   同じ場所を 32 ビット整数として見たもの
    #   lo/hi  同じ場所を 16 ビット 2 つとして見たもの (三菱の 32 ビット)
    WriteSource = Struct.new(:value, :long, :lo, :hi, keyword_init: true)

    # KV スクリプトの比較演算子
    COMPARISON = { eq: "=", ne: "<>", lt: "<", le: "<=", gt: ">", ge: ">=" }.freeze
    ARITHMETIC = { add: "+", sub: "-", mul: "*", div: "/" }.freeze

    attr_reader :lines, :layout

    attr_reader :dialect

    def initialize(level: 0, layout: MemoryLayout.default, dialect: KvsDialect.new,
                   features: Features.all)
      @lines = []
      @level = level
      @block_path = []
      @blocks_opened = 0
      @layout = layout
      @dialect = dialect
      @features = features
      @devices = dialect.devices_for(layout, self)
    end

    # いま開いている枝の道筋
    #
    # **字下げの深さだけでは兄弟の枝を見分けられません。** 枝を開くたびに
    # 別の番号を振るので、道筋が前方一致するかどうかで「同じ流れの中か」が
    # 分かります。アドレスを Z に載せた行が別の枝の中にあると、そこを通らずに
    # 読むことになるため、devices がこれを見て弾きます。
    def block_path = @block_path.dup

    # この機種に載せる組み込みメソッド
    #
    # **ここが OP_SEND の 24% の出どころです。** 外した型のメソッド
    # (`push` / `keys` / `<<` など) を落とすと振り分けごと消えます。
    def plain_methods
      BUILTIN_PLAIN_METHODS.select { |_, name| features.method?(name) }
    end

    # ブロックを取るメソッド。`each` は配列とハッシュのものなので外れ得る
    def block_methods
      BLOCK_METHODS.select { |code| features.method?(METHOD_NAMES.fetch(code)) }
    end

    # 述語 (any? / all? / none?) をこの機種に載せるか
    #
    # **1 つも無ければフレーム種別 6-8 は立ちません。** レシーバになる型
    # (配列とハッシュ) ごと外した機種では、`OP_SEND` の枝が無いので種別を
    # 書く場所がどこにもないからです (Q が今そうです)。
    #
    # **立たない種別を見る枝は OP_RETURN と反復にもあります。** そちらは
    # メソッド番号で分かれていないので、`features` を見ないと残ります。
    def predicates?
      PREDICATE_METHODS.any? { |code| features.method?(METHOD_NAMES.fetch(code)) }
    end

    # 述語のフレーム種別を順に。**載せていなければ 1 つも出しません**
    def each_predicate_kind(&)
      return unless predicates?

      MemoryLayout::PREDICATE_FRAME_KINDS.each(&)
    end

    # この機種に載せる機能 (tools/features.rb)
    #
    # **外した型の枝は生成しません。** かさばっているのは命令そのもの
    # ではなく、`OP_SEND` や `OP_GETIDX` のような共有する命令の中の型
    # ごとの枝だからです。
    attr_reader :features

    # この機種で指せるビットデバイス
    #
    # KV-X500 の ST はタイマ・カウンタを指せないため、そこだけ短くなります。
    # 外れた種別は生成コードから分岐ごと消え、VM は知らない種別として止めます。
    # Ruby プログラムから触れるラダーのデバイス
    #
    # **種別はメーカーごとに違います** (tools/device_set.rb)。生成コードが
    # 出す分岐はこの表から決まるので、機種を増やすときに触るのは表だけです。
    #
    # 並び順に意味があります。ワードが先・ビットが後で、生成コードは
    # 「種別 > 最後のワード種別」の 1 比較で見分けます。
    def device_set = dialect.device_set

    def word_devices = @word_devices ||= device_set.word_devices.map { |d| [d.type, d.name] }
    def bit_devices  = @bit_devices  ||= device_set.bit_devices.map { |d| [d.type, d.name, d.writable] }

    # ワードとビットの境目
    def last_word_type = device_set.last_word_type

    # --- デバイスの指し方 ---
    #
    # **機種で違うのはここだけです。** 中身は [tools/devices.rb](devices.rb) に
    # あります。算法 (型の区分・エラーコード・文字列の扱い) は機種によらないので、
    # この生成器の残りはそのまま共有します。
    attr_reader :devices

    def indexed_base       = devices.indexed_base
    def fixed_indexed_base = devices.fixed_indexed_base
    def state(addr)        = devices.state(addr)
    def state_long(addr)   = devices.state_long(addr)
    def block_offset(base) = devices.block_offset(base)
    def bytecode_offset    = devices.bytecode_offset
    def pool_offset        = devices.pool_offset
    def symbols_offset     = devices.symbols_offset
    def irep_table_offset  = devices.irep_table_offset
    def fixed_offset(base) = devices.fixed_offset(base)
    def reg_offset         = devices.reg_offset
    def ticks                       = devices.ticks_ref
    def tick_prev                   = devices.tick_prev_ref
    def clock_tag(period)           = devices.clock_tag_ref(period)
    def clock_value(period)         = devices.clock_value_ref(period)
    def tick_pulse(device, period)  = devices.tick_pulse_ref(device, period)
    def first_scan(device)          = devices.first_scan_ref(device)

    # バイトコードの現在位置を読み、PC を 1 つ進める
    def read_bytecode_into(dest) = devices.read_bytecode_into(dest)
    def peek_bytecode_into(dest) = devices.peek_bytecode_into(dest)

    # 命令ごとの下準備。**要るかどうかは機種が決めます**
    def prepare_instruction = devices.prepare_instruction

    # Z に載せたアドレスで 1 ワードを指す。**区切り記号は機種による**
    def word_at(z, offset = 0)  = devices.word_at(z, offset)
    def fixed_at(z, offset = 0) = devices.fixed_at(z, offset)


    # --- インスタンスループ ---

    # 実行するインスタンスを順に巡る。**巡り方は機種が決めます**
    def each_instance(&block) = devices.each_instance(&block)

    # レジスタファイルを 0 で埋める。**潰し方は機種が決めます**
    def clear_register_file(z) = devices.clear_register_file(z)

    # 汎用グローバル変数を 0 で埋める。同じく機種が決めます
    def clear_general_globals(z) = devices.clear_general_globals(z)

    # --- インデックスレジスタの退避・復元 ---
    #
    # **退避するかどうかも機種が決めます。** ラダーと取り合う資源かどうかが
    # 機種によるためです。
    def save_z_registers    = devices.save_index_registers
    def restore_z_registers = devices.restore_index_registers

    # --- ファイルレジスタのバンク ---
    #
    # --- 行の組み立て ---

    # 1 文を出す。**方言は dialect が決める** (KV 向けはそのまま出す)
    def line(text)
      rendered = dialect.statement(text)
      return if rendered.empty?

      @lines << (INDENT * @level + rendered)
    end

    def blank
      @lines << ""
    end

    def note(text)
      @lines << (INDENT * @level + dialect.comment(text))
    end
    alias comment note

    def indent
      @level += 1
      @blocks_opened += 1
      @block_path << @blocks_opened
    end

    def dedent
      @level -= 1
      @block_path.pop
    end

    # 命令ごとにインデックスレジスタの割り当てをリセットする
    def begin_instruction = devices.forget_slots

    # IF cond THEN <block> END IF
    def if_(cond)
      line "IF #{cond} THEN"
      indent
      yield
      dedent
      line "END IF"
    end
    alias if_block if_

    # IF cond THEN <block> ELSE ... 呼び出し側が ELSE 本体を出し end_block で閉じる
    def if_else_block(cond)
      line "IF #{cond} THEN"
      indent
      yield
      dedent
      line "ELSE"
      indent
    end

    def end_block
      dedent
      line "END IF"
    end

    # 範囲に入っているか / 外れているか
    #
    # **比較は `AND` / `OR` でつなげます。括弧が要るだけ**で、どちらの
    # 演算子も比較より優先度が高いためです。KV スクリプトも ST も同じ書き方で
    # 通ります (ST では比較が BOOL になるので論理演算になります)。
    #
    # **2026-11-27 まで入れ子の IF で書いていました。** 「KV スクリプトに AND が
    # 無い」という 2026-09-06 のコメントを確かめずに信じていたためです。
    # 1 か所 2 行 (内側の IF と END IF) 浮きます。
    def in_range(expr, min, max) = "(#{expr} >= #{min}) AND (#{expr} <= #{max})"

    def out_of_range(expr, min, max) = "(#{expr} < #{min}) OR (#{expr} > #{max})"

    # --- 値 (KV スクリプトの式文字列を返す) ---

    # オペランド a / b / c の格納先デバイス
    def operand(name)
      index = OPERAND_NAMES.index(name) or raise ArgumentError, "不明なオペランド: #{name}"

      state(layout.operand_a_addr + index)
    end

    def const(n) = n.to_s

    # 値スロットへの参照。1本の Z でタグと値の両方を指す
    #
    # 値は 32ビット整数 (.L) としても単精度実数 (.F) としても読めます。
    # どちらで読むかは実行時のタグで決まるため、生成コードは両方の書き方を
    # 出しておいて IF で選びます。
    Slot = KvDevices::Slot

    def reg_slot(name)      = devices.reg_slot([:reg, name], operand(name))
    def reg_next_slot(name) = devices.reg_slot([:reg_next, name], "#{operand(name)} + 1")
    # 引数 2 個のメソッド (`[]` と `sub`) の 2 つ目
    #
    # **枝ごとに載せ直します** (branch に枝の名前を渡します)。同じ鍵で覚えると
    # 先に通った枝の中の行を別の枝から読むことになり、`slot_ref` が止めます。
    # 振り分けの枝はどれか 1 つしか通らないので、載せる行も枝の中に要ります。
    def reg_third_slot(name, branch)
      devices.reg_slot([:reg_third, branch, name], "#{operand(name)} + 2", z: Z_VALUE)
    end
    # 定数プールは固定領域 (FM) にある
    def pool_slot(name)
      devices.pool_slot([:pool, name], operand(name))
    end

    def reg(name)      = reg_slot(name).value
    def reg_next(name) = reg_next_slot(name).value
    def pool(name)     = pool_slot(name).value

    def reg_tag(name)      = reg_slot(name).tag
    def reg_next_tag(name) = reg_next_slot(name).tag

    def binop(op, lhs, rhs) = "#{lhs} #{ARITHMETIC.fetch(op)} #{rhs}"
    def cmp(op, lhs, rhs)   = "#{lhs} #{COMPARISON.fetch(op)} #{rhs}"

    # 符号拡張して32ビットスクラッチに置く
    #
    # **やり方は機種によります。** KV のデバイスは符号なしなので上位ワードを
    # 手で埋めますが、三菱はラベルに型があるので変換 1 文で済みます
    # (`INT_TO_DINT`)。
    def sign_extend(value, bits)
      note "#{bits}ビット値を符号拡張して32ビットスクラッチに置く"
      devices.sign_extend(value, bits)
      scratch32
    end

    # 上位/下位ワードを並べて32ビット値にする
    def compose32(hi, lo)
      note "上位 * 65536 は16ビット演算になり桁上がりが落ちるため、"
      note "下位/上位ワードを並べて32ビットとして読む"
      line "#{scratch_lo} = #{lo}"
      line "#{scratch_hi} = #{hi}"
      scratch32
    end

    # 符号を反転した値を返す。**作り方は機種が決めます**
    #
    # KV は 16 ビットを 2 つ並べて 32 ビットを組み立てますが、型のある機種は
    # 1 文で書けます。
    def negate(value) = devices.negate(value)

    # --- 動作 ---

    # R[a] = 整数値
    def set_reg_int(name, value)
      dest = reg_slot(name)
      line "#{dest.value} = #{value}"
      line "#{dest.tag} = #{TT_INTEGER}"
    end

    # R[a] = nil / true / false / self
    #
    # 値ワードにも既定値を入れる。ビットデバイスへの書き込みが値だけで
    # 判定できるようにするため (true=1, false=nil=0)。
    def set_reg_special(name, tag)
      dest = reg_slot(name)
      line "#{dest.value} = #{TT_CANONICAL_VALUE.fetch(tag)}"
      line "#{dest.tag} = #{tag}"
    end

    # R[a] = R[b] (タグごと複製)
    def move_reg(dest_name, src_name)
      dest = reg_slot(dest_name)
      src = devices.reg_slot([:reg_src, src_name], operand(src_name), z: Z_SECONDARY)
      line "#{dest.value} = #{src.value}"
      line "#{dest.tag} = #{src.tag}"
    end

    # R[a] = Pool[b] (タグごと複製)
    def load_pool(dest_name, pool_name)
      dest = reg_slot(dest_name)
      src = pool_slot(pool_name)
      line "#{dest.value} = #{src.value}"
      line "#{dest.tag} = #{src.tag}"
    end

    # --- 数値演算の型振り分け ---
    #
    # KV スクリプトは整数と実数の混在を自動で昇格します (実機で確認済み)。
    # 2.5 + 3 は 5.5 になり、.F への代入は数値変換されます。したがって
    # faRuby がすることは「タグを見て .F と .L のどちらの書き方を出すか」
    # だけで、IEEE754 を手で組み立てる必要はありません。
    #
    # 整数どうしの経路を残すのは、32ビット整数が単精度の仮数 (24ビット) に
    # 収まらないためです。すべて実数にすると大きな整数の精度が落ちます。

    # 両オペランドの型で分岐し、実数が絡む場合と整数どうしで別の本体を出す
    #
    # rhs_tag が nil のオペランド (バイトコードの即値) は常に整数として扱う。
    def numeric_dispatch(lhs, rhs, rhs_tag: nil, &body)
      is_float = ->(tag) { "#{tag} = #{TT_FLOAT}" }

      if rhs_tag.nil?
        # 即値は整数固定。左辺の型だけで 2 分岐
        if_else_block(is_float.(lhs.tag)) { body.call(:float, lhs.float, rhs) }
        body.call(:integer, lhs.value, rhs)
        end_block
        return
      end

      if_else_block(is_float.(lhs.tag)) do
        if_else_block(is_float.(rhs_tag)) { body.call(:float, lhs.float, rhs.float) }
        body.call(:float, lhs.float, rhs.value)
        end_block
      end
      if_else_block(is_float.(rhs_tag)) { body.call(:float, lhs.value, rhs.float) }
      body.call(:integer, lhs.value, rhs.value)
      end_block
      end_block
    end

    # R[a] = R[a] + R[a+1]
    #
    # 文字列どうしなら連結します。**判定は整数どうしの枝の中**に置きます。
    # 足し算は最も多く通る経路なので、手前に比較を足すと全体が遅くなります。
    def set_reg_add(name, heap_code)
      dest = reg_slot(name)
      rhs = reg_next_slot(name)

      numeric_dispatch(dest, rhs, rhs_tag: rhs.tag) do |kind, l, r|
        if kind == :float
          line "#{dest.float} = #{binop(:add, l, r)}"
          line "#{dest.tag} = #{TT_FLOAT}"
        else
          if_else_block("#{dest.tag} = #{TT_STRING}") { add_strings(dest, rhs, heap_code) }
          line "#{dest.value} = #{binop(:add, l, r)}"
          line "#{dest.tag} = #{TT_INTEGER}"
          end_block
        end
      end
    end

    # R[a] = R[a] * R[a+1]。**文字列なら繰り返し**
    #
    # mruby は型にかかわらず `OP_MUL` を出します。判定は `OP_ADD` の継ぎ足しと
    # 同じく整数どうしの枝の中で行います (実数が絡めば数値の掛け算です)。
    def set_reg_mul(name, type_code, heap_code)
      dest = reg_slot(name)
      rhs = reg_next_slot(name)

      numeric_dispatch(dest, rhs, rhs_tag: rhs.tag) do |kind, l, r|
        if kind == :float
          line "#{dest.float} = #{binop(:mul, l, r)}"
          line "#{dest.tag} = #{TT_FLOAT}"
        else
          if_else_block("#{dest.tag} = #{TT_STRING}") do
            repeat_string(dest, rhs, type_code, heap_code)
          end
          line "#{dest.value} = #{binop(:mul, l, r)}"
          line "#{dest.tag} = #{TT_INTEGER}"
          end_block
        end
      end
    end

    # R[a] = R[a] * R[a+1] の文字列版 (`"ab" * 3`)
    #
    # **元を繰り返し継ぎ足します。** 継ぎ足しそのものは `+` と同じヘルパーで、
    # 回数のぶん回すだけです。空文字列や 0 回も通ります (Ruby と同じ)。
    def repeat_string(dest, rhs, type_code, heap_code)
      if_("#{rhs.tag} <> #{TT_INTEGER}") do
        note "繰り返す回数は整数だけ"
        vm_error(type_code)
      end
      if_("#{rhs.value} < 0") do
        note "負の回数。Ruby は ArgumentError"
        vm_error(type_code)
      end
      if_("#{rhs.value} > #{layout.max_string_bytes}") do
        note "1 スロットに収まらない回数"
        vm_error(heap_code)
      end
      alloc_check(heap_code)
      line "#{str_count} = #{rhs.value}   ' 繰り返す回数"
      string_header_into(4, dest.value)
      line "#{scratch32_b} = #{word_at(4, MemoryLayout::ARRAY_LENGTH)}   ' 元のバイト数"
      note "1 スロットに収まること"
      line "Z6 = #{scratch32_b} * #{str_count}"
      if_("Z6 > #{layout.max_string_bytes}") { vm_error(heap_code) }

      alloc_header_into(3)
      line "#{word_at(3, MemoryLayout::ARRAY_LENGTH)} = 0"
      line "#{scratch32} = 0   ' 新しいスロットは空から始める"
      if_("#{str_count} > 0") do
        note "回数のぶん継ぎ足す。**元も先も Z4 / Z3 のまま変わりません**"
        line "FOR #{str_index} = 1 TO #{str_count}"
        indent
        append_string_bytes
        dedent
        line "NEXT"
      end
      alloc_commit(dest, TT_STRING)
    end

    # R[a] = R[a] <op> R[a+1] / R[a] <op> 即値
    def set_reg_arith(name, op, immediate: nil)
      dest = reg_slot(name)
      rhs = immediate ? operand(immediate) : reg_next_slot(name)
      rhs_tag = immediate ? nil : reg_next_tag(name)

      numeric_dispatch(dest, rhs, rhs_tag: rhs_tag) do |kind, l, r|
        if kind == :float
          line "#{dest.float} = #{binop(op, l, r)}"
          line "#{dest.tag} = #{TT_FLOAT}"
        else
          line "#{dest.value} = #{binop(op, l, r)}"
          line "#{dest.tag} = #{TT_INTEGER}"
        end
      end
    end

    # R[a] = (R[a] <op> R[a+1]) ? true : false
    #
    # 数値は型が違っても値で比べる (Ruby では 1 < 1.5 も 1 == 1.0 も成り立つ)。
    def set_reg_cmp(name, op)
      dest = reg_slot(name)
      rhs = reg_next_slot(name)

      numeric_dispatch(dest, rhs, rhs_tag: reg_next_tag(name)) do |_kind, l, r|
        if_else_block(cmp(op, l, r)) { assign_bool(dest, true) }
        assign_bool(dest, false)
        end_block
      end
    end

    # R[a] = (lhs <op> rhs) ? true : false (型を見ない単純比較)
    def set_reg_bool(name, op, lhs, rhs)
      dest = reg_slot(name)
      if_else_block(cmp(op, lhs, rhs)) { assign_bool(dest, true) }
      assign_bool(dest, false)
      end_block
    end

    # R[a] = (R[a] == R[a+1]) ? true : false
    #
    # 型が違えば等しくない (Ruby では nil == false も 1 == true も偽)。
    # 値だけを比べると nil と false と 0 が同一になってしまう。
    def set_reg_eq(name)
      eq_into(reg_slot(name), reg_next_slot(name))
    end

    def eq_into(lhs, rhs, negate: false)
      note "数値は型が違っても値で比べる (Ruby では 1 == 1.0 は真)"
      note "数値以外は型と値の両方が一致したときだけ真 (nil == false は偽)"
      note "結果を R[a] に書くと比較元が壊れるため、先に判定してから代入する"
      line "#{scratch_lo} = 0"
      note "シンボルや配列のタグは #{TT_INTEGER} より大きいので、上限も見ないと"
      note "番号やスロット番号が数値として比べられてしまう"
      lhs_numeric = numeric_flag_into(3, lhs.tag)
      rhs_numeric = numeric_flag_into(4, rhs.tag)

      if_else_block(lhs_numeric) do
        if_else_block(rhs_numeric) do
          numeric_dispatch(lhs, rhs, rhs_tag: rhs.tag) do |_kind, l, r|
            if_(cmp(:eq, l, r)) { line "#{scratch_lo} = 1" }
          end
        end
        note "数値と非数値は等しくない"
        end_block
      end
      if_(cmp(:eq, lhs.tag, rhs.tag)) do
        if_else_block(cmp(:eq, lhs.tag, const(TT_STRING))) do
          compare_string_content(lhs.value, rhs.value)
          if_("#{str_flag} = 1") { line "#{scratch_lo} = 1" }
        end
        if_(cmp(:eq, lhs.value, rhs.value)) { line "#{scratch_lo} = 1" }
        end_block
      end
      end_block

      if_else_block("#{scratch_lo} = 1") { assign_bool(lhs, !negate) }
      assign_bool(lhs, negate)
      end_block
    end

    # R[a] = R[a] / R[a+1]
    #
    # 整数どうしは Ruby と同じ切り下げ。実数が絡めば実数除算。
    def set_reg_div(name, error_code)
      dest = reg_slot(name)
      rhs = reg_next_slot(name)

      numeric_dispatch(dest, rhs, rhs_tag: reg_next_tag(name)) do |kind, l, r|
        kind == :float ? float_div(dest, l, r) : integer_div(dest, l, r, error_code)
      end
    end

    # R[a] = global[symbols[b]]
    #
    # **普通の読み取りを先に置きます。** 種別を 1 回見るだけで済むので、
    # 桁付きやデバイス族のための比較を通りません。命令の本体に置いた比較は
    # その命令が走るたびに効くため、いちばん多く通る枝を先頭にします。
    def load_global_into_reg(dest, sym_operand, heap_code)
      device_table_lookup(sym_operand)
      note "レジスタアドレス"
      slot = global_reg_slot(dest)
      note "種別で 4 つに分ける。いちばん多い普通のデバイスがここで決まる"
      chain_head(true, "Z1 = #{SYMBOL_KIND_VALUE}")
      indent
      device_dispatch(:read, slot: slot, error_code: 0x15)
      dedent
      chain_head(false, "Z1 = #{SYMBOL_KIND_GLOBAL}")
      indent
      note "汎用グローバルは値スロット。型タグごと写す"
      line "Z3 = Z6"
      copy_slot(from: slot_on(3), to: slot)
      dedent
      chain_head(false, "Z1 = #{SYMBOL_KIND_IVAR}")
      indent
      ivar_addr_into(3)
      copy_slot(from: slot_on(3), to: slot)
      dedent
      chain_head(false, "Z1 = #{SYMBOL_KIND_FAMILY}")
      indent
      assign_device_ref(slot)
      dedent
      line "ELSE"
      indent
      load_string_from_device(slot, 0x15, heap_code)
      dedent
      line "END IF"
    end

    # デバイスから文字列を読む
    #
    # **桁数がそのままバイト数**です。桁が空白や 0 で埋まっていれば、それも
    # 中身に入ります。**何も落としません。** 落とす規則を持つと、末尾の空白が
    # 意味を持つデータを扱えなくなるためです。
    #
    # 桁の無い `T` (桁数 0) は読めません。書くときは終端付きの意味ですが、
    # 読むときは長さが決まらないためです。
    #
    # 並びが同じ (1 ワード 2 バイト、先の文字が上位) なので、ワード単位で
    # そのまま写せます。**プールを 1 スロット使います。**
    def load_string_from_device(slot, error_code, heap_code)
      note "文字列を読めるのは #{word_devices.map(&:last).join(' / ')} だけ"
      note "**この検査は FOR の外に置く。** 中の BREAK は FOR を抜けるだけで"
      note "命令ループから出られず、エラーを書いてもそのまま走り続ける"
      if_("Z5 > #{last_word_type}") { vm_error(error_code) }
      line "#{str_temp} = Z8 / #{ACCESS_STR_LENGTH_SCALE}   ' 桁数 = バイト数"
      if_("#{str_temp} = 0") do
        note "桁の無い T は読めない。長さが決まらない"
        vm_error(error_code)
      end
      if_("#{str_temp} > #{layout.max_string_bytes}") do
        note "1 スロットに収まらない桁数"
        vm_error(heap_code)
      end
      alloc_check(heap_code)

      alloc_header_into(3)
      line "#{word_at(3, MemoryLayout::ARRAY_LENGTH)} = #{str_temp}"
      note "ワード単位で写す。並びが同じなので詰め替えは要らない"
      line "#{str_limit} = #{str_temp} + 1"
      line "#{str_limit} = #{str_limit} / 2   ' ワード数"
      if_("#{str_limit} > 0") do
        line "#{str_limit} = #{str_limit} - 1"
        line "FOR #{str_index} = 0 TO #{str_limit}"
        indent
        line "Z4 = #{str_index} + Z6   ' デバイスの位置"
        note "ワードデバイスから 1 ワード。種別は FOR に入る前に検査済み"
        first = true
        last = device_set.word_devices.last
        device_set.word_devices.each do |device|
          if device == last
            line "ELSE"
          else
            chain_head(first, "Z5 = #{device.type}")
            first = false
          end
          indent
          line "Z7 = #{devices.raw_word(device, 4)}"
          dedent
        end
        line "END IF"
        line "Z4 = #{str_index} + Z3 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        line "#{word_at(4, 0)} = Z7"
        dedent
        line "NEXT"
      end
      note "桁が奇数なら最後のワードの下位バイトは桁の外。0 にして中身に混ぜない"
      note "残すと同じ中身どうしの == がワード単位の比較で外れる"
      line "#{str_limit} = #{str_temp} / 2"
      line "#{str_flag} = #{str_limit} * 2"
      if_("#{str_temp} <> #{str_flag}") do
        line "Z4 = #{str_limit} + Z3 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        line "Z7 = #{word_at(4, 0)}"
        devices.high_byte_of("Z7")
        line "#{word_at(4, 0)} = Z7 * 256"
      end
      alloc_commit(slot, TT_STRING)
    end

    def store_reg_into_global(sym_operand, src)
      device_table_lookup(sym_operand)
      note "レジスタアドレス"
      slot = global_reg_slot(src)
      chain_head(true, "Z1 = #{SYMBOL_KIND_GLOBAL}")
      indent
      note "汎用グローバルは値スロット。型タグごと写す"
      line "Z3 = Z6"
      copy_slot(from: slot, to: slot_on(3))
      dedent
      chain_head(false, "Z1 = #{SYMBOL_KIND_IVAR}")
      indent
      ivar_addr_into(3)
      copy_slot(from: slot, to: slot_on(3))
      dedent
      chain_head(false, "Z1 = #{SYMBOL_KIND_FAMILY}")
      indent
      note "デバイス族そのものへの代入 ($DM = 1) は意味を持たない"
      vm_error(0x16)
      dedent
      # **桁の検査はここでは枝ではなく `ELSE` の中です。** 連枝の続きなので
      # 枝が全部外れても閉じる必要があり、閉じるのは呼ぶ側です
      write_value_branches(slot, 0x16, first: false, width_branch: false) do
        if features.strings?
          if_("Z8 >= #{ACCESS_STR}") do
            note "文字列の桁 (T) に文字列以外を書こうとした"
            vm_error(0x16)
          end
        end
        prepare_write_scratches(slot)
        device_dispatch(:write, slot: slot, error_code: 0x16)
      end
    end

    # 文字列をデバイスへ書く
    #
    # 2 つの形があります。桁数はシンボル表の幅ワードに
    # `#{'ACCESS_STR'} + 桁数 * #{'ACCESS_STR_LENGTH_SCALE'}` で詰めてあります。
    #
    #   桁数 0  終端付き。バイト列の後ろに 0 を 1 つ足す
    #   桁数 n  固定長。足りなければ FARUBY_STR_FILL で埋め、
    #           はみ出す分は切り詰める。ちょうどなら終端は書かない
    #
    # 並びが同じ (1 ワード 2 バイト、先の文字が上位) なので、中身が 2 バイトとも
    # 揃っているワードはそのまま写します。半端になるのは末尾の 1 ワードだけです。
    def store_string_into_device(slot, error_code)
      note "文字列を書けるのは #{word_devices.map(&:last).join(' / ')} だけ"
      note "**この検査は FOR の外に置く。** 中の BREAK は FOR を抜けるだけで"
      note "命令ループから出られず、エラーを書いてもそのまま走り続ける"
      if_("Z5 > #{last_word_type}") { vm_error(error_code) }
      note "桁数。0 なら終端付き"
      line "Z7 = Z8 / #{ACCESS_STR_LENGTH_SCALE}"
      note "文字列スロットの見出し"
      line "Z4 = #{slot.value}"
      line "Z4 = Z4 * #{layout.array_slot_words} + #{block_offset(layout.array_pool_base)}"
      line "#{scratch32_b} = #{word_at(4, MemoryLayout::ARRAY_LENGTH)}   ' バイト数"

      note "書く長さと埋めるバイトを決める"
      if_else_block("Z7 = 0") do
        note "終端付き。バイト列 + 0"
        line "#{scratch32} = #{scratch32_b} + 1"
        line "Z8 = 0"
      end
      note "固定長。余りは FARUBY_STR_FILL"
      line "#{scratch32} = Z7"
      line "Z8 = #{state(layout.str_fill_addr)}"
      end_block

      note "中身の長さ。桁からはみ出す分は切り詰める"
      if_("#{scratch32_b} > #{scratch32}") { line "#{scratch32_b} = #{scratch32}" }

      note "ワード数。奇数バイトなら最後のワードの下位バイトは埋めるバイト"
      line "Z2 = #{scratch32} + 1"
      line "Z2 = Z2 / 2"
      if_("Z2 > 0") do
        line "Z2 = Z2 - 1"
        line "FOR Z3 = 0 TO Z2"
        indent
        line "Z1 = Z3 * 2   ' 先頭バイトの位置"
        line "Z7 = Z1 + 1"
        if_else_block("Z7 < #{scratch32_b}") do
          note "2 バイトとも中身。並びが同じなのでそのまま写す"
          line "Z7 = Z3 + Z4 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
          line "Z7 = #{word_at(7, 0)}"
        end
        note "末尾の半端なワード。バイトごとに決める"
        line "Z7 = 0"
        if_else_block("Z1 < #{scratch32_b}") do
          line "Z7 = Z3 + Z4 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
          line "Z7 = #{word_at(7, 0)}"
          note "上位バイトだけ中身"
          devices.high_byte_of("Z7")
        end
        if_("Z1 < #{scratch32}") { line "Z7 = Z8" }
        end_block
        line "Z7 = Z7 * 256"
        line "Z1 = Z1 + 1"
        if_("Z1 < #{scratch32}") { line "Z7 = Z7 + Z8" }
        end_block

        note "ワードデバイスへ 1 ワード。種別は FOR に入る前に検査済み"
        line "Z1 = Z3 + Z6"
        first = true
        last = device_set.word_devices.last
        device_set.word_devices.each do |device|
          if device == last
            line "ELSE"
          else
            chain_head(first, "Z5 = #{device.type}")
            first = false
          end
          indent
          line "#{devices.raw_word(device, 1)} = Z7"
          dedent
        end
        line "END IF"
        dedent
        line "NEXT"
      end
    end

    # --- 添字によるデバイスアクセス ---
    #
    # $DM[100 + i] のように実行時にアドレスを決める経路です。
    # OP_GETIDX / OP_SETIDX は専用命令なので、メソッド呼び出しは要りません。

    # R[a] = R[a][R[a+1]]
    def load_device_index(name, error_code, heap_code)
      ref = reg_slot(name)          # デバイス参照または配列 (結果の格納先でもある)
      index = reg_next_slot(name)   # 添字

      line "IF #{ref.tag} = #{TT_DEVICE} THEN"
      indent
      device_ref_lookup(ref, index.value, error_code)
      if features.strings?
        if_else_block("Z8 >= #{ACCESS_STR}") { load_string_from_device(ref, error_code, heap_code) }
        device_dispatch(:read, slot: ref, error_code: error_code)
        end_block
      else
        device_dispatch(:read, slot: ref, error_code: error_code)
      end
      dedent
      if features.arrays?
        line "ELSE IF #{ref.tag} = #{TT_ARRAY} THEN"
        indent
        load_array_index(ref, index)
        dedent
      end
      if features.hashes?
        line "ELSE IF #{ref.tag} = #{TT_HASH} THEN"
        indent
        load_hash_index(ref, index)
        dedent
      end
      if features.strings?
        line "ELSE IF #{ref.tag} = #{TT_STRING} THEN"
        indent
        load_string_index(ref, index, heap_code)
        dedent
      end
      line "ELSE IF #{ref.tag} = #{TT_INTEGER} THEN"
      indent
      load_integer_bit(ref, index, error_code)
      dedent
      line "ELSE"
      indent
      note "デバイス参照・配列・ハッシュ・文字列・整数以外への添字アクセスは未対応"
      vm_error(error_code)
      end_block
    end

    # 整数のビットを 1 つ取る (Ruby の Integer#[])
    #
    # **PLC はビットを扱う場面が多いので、`(n >> i) & 1` と書かずに済ませます。**
    # Ruby と同じで、添字が負なら 0、32 以上なら符号ビットです (上は無限に
    # 符号が続いているものとして扱います)。
    #
    # ずらし方は `>>` と同じものを使います。KV のシフトが論理か算術か
    # 分からないため、負の値は反転して挟みます。
    def load_integer_bit(ref, index, error_code)
      if_("#{index.tag} <> #{TT_INTEGER}") { vm_error(error_code) }
      note "整数のビットを 1 つ取る (Ruby の Integer#[])"
      if_else_block("#{index.value} < 0") do
        note "添字が負なら 0 (Ruby と同じ)"
        line "#{ref.value} = 0"
      end
      line "#{scratch32_b} = #{index.value}   ' 桁数"
      emit_shift(ref, false)
      devices.bit_op(ref.value, ref.value, "AND", "1")
      end_block
    end

    # デバイスへ書く値の型で分ける
    #
    # **外した型の枝は出しません。** 全部外れると分岐そのものが消え、
    # 数値をそのまま書くだけになります (Q で 1 割ほど効きます)。
    # `first:` が偽なら、外側の連枝がすでに開いています (`OP_SETGV` は種別の
    # 連枝の続きです)。その場合は枝が全部外れても `ELSE` を閉じる必要があります。
    def write_value_branches(value, error_code, first: true, width_branch: true, &plain)
      branches = []
      if features.strings?
        branches << ["#{value.tag} = #{TT_STRING}", -> { store_string_into_device(value, error_code) }]
      end
      if features.arrays?
        branches << ["#{value.tag} = #{TT_ARRAY}", -> { store_array_into_device(value, error_code) }]
      end
      if features.hashes?
        branches << ["#{value.tag} = #{TT_HASH}", lambda {
          note "ハッシュはデバイスへ写せない。鍵の並べ方が決まらない"
          vm_error(error_code)
        }]
      end
      if features.strings? && width_branch
        branches << ["Z8 >= #{ACCESS_STR}", lambda {
          note "文字列の桁 (T) に文字列以外を書こうとした"
          vm_error(error_code)
        }]
      end

      # 枝が無く、連枝も開いていなければ分岐そのものが要らない
      return plain.call if branches.empty? && first

      branches.each do |condition, body|
        chain_head(first, condition)
        first = false
        indent
        body.call
        dedent
      end
      line "ELSE"
      indent
      plain.call
      dedent
      line "END IF"
    end

# R[a][R[a+1]] = R[a+2]
    def store_device_index(name, error_code, heap_code)
      ref = reg_slot(name)
      index = reg_next_slot(name)
      value = devices.reg_slot([:reg_value, name], "#{operand(name)} + 2", z: Z_VALUE)

      line "IF #{ref.tag} = #{TT_DEVICE} THEN"
      indent
      device_ref_lookup(ref, index.value, error_code)
      write_value_branches(value, error_code) do
        prepare_write_scratches(value)
        device_dispatch(:write, slot: value, error_code: error_code)
      end
      dedent
      if features.arrays?
        line "ELSE IF #{ref.tag} = #{TT_ARRAY} THEN"
        indent
        store_array_index(ref, index, value, error_code, heap_code)
        dedent
      end
      if features.hashes?
        line "ELSE IF #{ref.tag} = #{TT_HASH} THEN"
        indent
        store_hash_index(ref, index, value, heap_code)
        dedent
      end
      line "ELSE"
      indent
      note "デバイス参照・配列・ハッシュ以外への添字代入は未対応"
      vm_error(error_code)
      end_block
    end

    # --- 配列の添字アクセス ---
    #
    # Z1 は R[a] (配列そのもの)、Z2 は R[a+1] (添字)、Z3 は OP_SETIDX の
    # R[a+2] (書き込む値) が使っています。**Z4 以降しか使えません。**

    Z_ARRAY_SLOT    = 4   # スロットの見出し
    Z_ARRAY_ELEMENT = 5   # 要素の先頭

    # スロットの見出しを Z4 に、要素数を32ビットスクラッチ B に置く
    #
    # ref は R[a] で結果の格納先でもあるため、**書き換える前に**呼びます。
    def array_slot_into_z(ref)
      note "スロットの見出し。R[a] を書き換える前に読む"
      line "Z#{Z_ARRAY_SLOT} = #{ref.value}"
      line "Z#{Z_ARRAY_SLOT} = Z#{Z_ARRAY_SLOT} * #{layout.array_slot_words} + " \
           "#{block_offset(layout.array_pool_base)}"
      line "#{scratch32_b} = #{word_at(Z_ARRAY_SLOT, MemoryLayout::ARRAY_LENGTH)}" \
           "   ' 要素数"
    end

    # 負の添字を後ろからの位置に直して32ビットスクラッチに置く
    #
    # Ruby の a[-1] は最後の要素です。直しても負のままなら範囲外。
    def normalize_array_index(index)
      note "負の添字は後ろから数える (Ruby の a[-1] は最後の要素)"
      line "#{scratch32} = #{index.value}"
      if_("#{scratch32} < 0") { line "#{scratch32} = #{scratch32} + #{scratch32_b}" }
    end

    # 添字の位置にある要素の先頭を Z5 に置く
    def array_element_into_z
      line "Z#{Z_ARRAY_ELEMENT} = #{scratch32}"
      line "Z#{Z_ARRAY_ELEMENT} = Z#{Z_ARRAY_ELEMENT} * #{SLOT_WORDS} + Z#{Z_ARRAY_SLOT} + " \
           "#{MemoryLayout::ARRAY_HEADER_WORDS}"
      slot_on(Z_ARRAY_ELEMENT)
    end

    # R[a] = nil (添字が範囲外のとき)
    def set_slot_nil(slot)
      line "#{slot.value} = #{TT_CANONICAL_VALUE.fetch(TT_NIL)}"
      line "#{slot.tag} = #{TT_NIL}"
    end

    # R[a] = R[a][R[a+1]] (文字列)
    #
    # Ruby と同じく**1 文字の文字列**を返します。範囲外は nil です。
    # 負の添字は後ろから数えるので、先に文字数を数えます。
    #
    # **プールを 1 スロット使います。** ループの中で呼び続けると使い切ります。
    def load_string_index(ref, index, heap_code)
      string_header_into(4, ref.value)
      line "#{scratch32} = #{index.value}"
      if_("#{scratch32} < 0") do
        note "負の添字は後ろから数える。文字数が要るので一度なめる"
        line "#{str_target} = #{str_no_target}"
        scan_string_characters
        line "#{scratch32} = #{scratch32} + #{str_count}"
      end
      line "IF #{scratch32} < 0 THEN"
      indent
      note "後ろから数えても先頭より前。範囲外は nil (Ruby と同じ)"
      set_slot_nil(ref)
      dedent
      line "ELSE IF #{scratch32} > #{layout.max_string_bytes} THEN"
      indent
      note "1 文字 1 バイト以上なので、バイト数を超える番号は必ず範囲外"
      set_slot_nil(ref)
      dedent
      line "ELSE"
      indent
      line "#{str_target} = #{scratch32}"
      scan_string_characters
      if_else_block("#{str_found} >= #{str_limit}") do
        note "そこまで文字が無い。範囲外は nil (Ruby と同じ)"
        set_slot_nil(ref)
      end
      alloc_check(heap_code)
      string_header_into(3, gc_found)
      line "#{scratch32} = 0   ' 新しいスロットは空から始める"
      line "#{scratch32_b} = #{str_found_end} - #{str_found}   ' その文字のバイト数"
      append_string_bytes(source_offset: str_found)
      alloc_commit(ref, TT_STRING)
      end_block
      dedent
      line "END IF"
    end

    # R[a] = R[a][R[a+1]] (配列)
    #
    # 範囲外は Ruby と同じく nil。エラーにはしません。
    def load_array_index(ref, index)
      array_slot_into_z(ref)
      normalize_array_index(index)
      note "範囲外は nil (Ruby と同じ)。エラーにはしない"
      line "IF #{scratch32} < 0 THEN"
      indent
      set_slot_nil(ref)
      dedent
      line "ELSE IF #{scratch32} >= #{scratch32_b} THEN"
      indent
      set_slot_nil(ref)
      dedent
      line "ELSE"
      indent
      element = array_element_into_z
      line "#{ref.value} = #{element.value}"
      line "#{ref.tag} = #{element.tag}"
      end_block
    end

    # R[a][R[a+1]] = R[a+2] (配列)
    #
    # Ruby は要素数を超える添字への代入で配列を伸ばし、間を nil で埋めます。
    # 容量は固定なので、**容量を超えたらエラー**です。
    def store_array_index(ref, index, value, error_code, heap_code)
      array_slot_into_z(ref)
      normalize_array_index(index)
      if_("#{scratch32} < 0") do
        note "後ろから数えても先頭より前 (Ruby は IndexError)"
        vm_error(error_code)
      end
      if_("#{scratch32} >= #{layout.max_array_len}") do
        note "1 スロットの容量を超える位置"
        vm_error(heap_code)
      end
      note "要素数を超える位置への代入は、間を nil で埋めて伸ばす"
      if_("#{scratch32} > #{scratch32_b}") do
        line "Z6 = #{scratch32_b}   ' 埋め始め (今の要素数)"
        line "Z7 = #{scratch32}"
        line "Z7 = Z7 - 1   ' 埋め終わり。ここは添字 > 要素数 >= 0 なので 0 未満にならない"
        line "FOR Z8 = Z6 TO Z7"
        indent
        line "Z#{Z_ARRAY_ELEMENT} = Z8 * #{SLOT_WORDS} + Z#{Z_ARRAY_SLOT} + " \
             "#{MemoryLayout::ARRAY_HEADER_WORDS}"
        set_slot_nil(slot_on(Z_ARRAY_ELEMENT))
        dedent
        line "NEXT"
      end
      if_("#{scratch32} >= #{scratch32_b}") do
        line "Z6 = #{scratch32}"
        line "#{word_at(Z_ARRAY_SLOT, MemoryLayout::ARRAY_LENGTH)} = Z6 + 1" \
             "   ' 要素数を伸ばす"
      end
      element = array_element_into_z
      line "#{element.value} = #{value.value}"
      line "#{element.tag} = #{value.tag}"
    end

    # --- 実行中の irep ---

    # 実行をトップレベルの irep に戻す (リセット時)
    #
    # IREP テーブルの 0 番から VM 状態へ写します。テーブルの内容はプログラムを
    # 転送するたびに変わるため、生成コードに焼き込むことはできません。
    def reset_to_top_irep
      note "実行中の irep をトップレベル (0番) に戻す"
      # **旗を落とすのは必須です。** ここは以前レジスタファイルの先頭で、
      # 配置を変えた PLC には R[0] の型タグ (10) が残っていました。立った
      # ままだと最初の命令で b を 2 バイト読み、以降の切れ目が全部ずれます
      # (実機で「未知のオペコード 134」になりました)
      line "#{ext2} = 0      ' OP_EXT2 の旗"
      line "#{state(layout.frame_sp_addr)} = 0      ' 呼び出しの深さ"
      line "#{array_sp} = 0      ' 配列プールの空き先頭"
      line "#{gc_cursor} = #{layout.max_arrays}      ' 空き表は空 (走査してから配る)"
      line "#{state(layout.reg_base_addr)} = #{layout.offset_of(layout.reg_file_base)}" \
           "      ' レジスタ窓の先頭"
      line "#{state(layout.cur_irep_addr)} = 0"
      load_irep_state(irep_table_offset)
    end

    # IREP テーブルの 1 エントリを VM 状態へ写す
    #
    # 命令ごとにテーブルを引くとスキャンタイムが延びるため、切り替え時に
    # 写して使います。table_expr はエントリ先頭を指す Z の設定式。
    def load_irep_state(table_expr)
      note "IREP テーブルから実行中の irep の情報を写す"
      line "Z#{Z_PRIMARY} = #{table_expr}"
      { MemoryLayout::IREP_BYTECODE     => layout.cur_bytecode_addr,
        MemoryLayout::IREP_BYTECODE_LEN => layout.bytecode_len_addr,
        MemoryLayout::IREP_POOL         => layout.cur_pool_addr,
        MemoryLayout::IREP_SYMBOLS      => layout.cur_symbols_addr,
        MemoryLayout::IREP_NREGS        => layout.nregs_addr }.each do |field, addr|
        line "#{state(addr)} = #{fixed_at(Z_PRIMARY, field)}"
      end
    end

    # --- メソッドの定義と呼び出し ---

    # R[a] = 子 irep b への参照 (OP_METHOD)
    #
    # irep は階層ごとに並べてあり同じ親の子が連続するため、実行中の irep の
    # 「最初の子の番号」に b を足せば通し番号になります。
    def load_child_irep(name, child_name, error_code)
      child_irep_into(scratch_lo, child_name, error_code)
      dest = reg_slot(name)
      line "#{dest.word(0)} = #{scratch_lo}   ' 本体の irep"
      line "#{dest.word(1)} = #{MemoryLayout::FRAME_NONE}   ' メソッドは外側を見ない"
      line "#{dest.tag} = #{TT_PROC}"
    end

    # 親から見た子の番号を通し番号に直す
    def child_irep_into(dest, child_name, error_code)
      note "実行中の irep の最初の子の番号に、親から見た子の番号を足す"
      line "Z3 = #{state(layout.cur_irep_addr)} * #{MemoryLayout::IREP_TABLE_STRIDE} + " \
           "#{irep_table_offset}"
      line "Z4 = Z3 + #{MemoryLayout::IREP_FIRST_CHILD}"
      line "#{dest} = #{fixed_at(4)} + #{operand(child_name)}"
      if_("#{dest} >= #{state(layout.num_ireps_addr)}") do
        note "指す先の irep が無い"
        vm_error(error_code)
      end
    end

    # インスタンス変数 n 番目の値スロットのアドレスを Z<z> に置く
    #
    # **置き場所は self (R[0]) が持っているスロット**です。値は スロット + 1
    # なので 1 引きます (0 は main)。何番目かはシンボル表の 1 ワード目
    # (Z5) に入っていて、ホストがコンパイル時に解決しています。
    def ivar_addr_into(z)
      note "インスタンス変数はレシーバの中。self のスロットの Z5 番目"
      self_slot = devices.reg_slot([:reg_self, :ivar], "0", z: Z_VALUE)
      line "Z#{z} = (#{self_slot.word(0)} - 1) * #{layout.array_slot_words} + " \
           "#{block_offset(layout.array_pool_base)} + #{MemoryLayout::ARRAY_HEADER_WORDS}"
      line "Z#{z} = Z#{z} + Z5 * #{SLOT_WORDS}"
    end

# R[a] = クラス (OP_CLASS / OP_GETCONST)
    #
    # **実行時にクラスを作りません。** ホストがコンパイル時に番号を振って
    # シンボル表の 1 ワード目に入れてあるので、読んで置くだけです。
    def load_class(name, sym_name, error_code)
      method_table_lookup(sym_name)
      if_("Z4 <> #{SYMBOL_KIND_CLASS}") do
        note "クラス名でないシンボルを定数として読もうとした"
        vm_error(error_code)
      end
      dest = reg_slot(name)
      line "#{dest.value} = Z5   ' クラス番号"
      line "#{dest.tag} = #{TT_CLASS}"
    end

    # R[a] = 定数 (OP_GETCONST)
    #
    # **クラス名と利用者の定数が同じ命令で来ます。** `Counter.new` の
    # `Counter` も `LIMIT` も `OP_GETCONST` なので、シンボルの種別で分けます。
    # ホスト側は `OP_CLASS` に出てきた名前だけをクラスとして登録するので、
    # 残りは定数です (tools/plc_codegen.rb)。
    #
    # **定数は汎用グローバルのスロットに置いてあります。** 読み方は `$foo` と
    # 同じで、VM に新しい置き場は要りません。
    # **アドレスは `global_reg_slot` で取ります。** `reg_slot` はレジスタの
    # アドレスを Z1 に置くので、`device_table_lookup` が Z1 に入れた**種別を
    # 潰します。** 実機で ERROR=3 になりました — シミュレータは Z を持たない
    # ので、この形は生成コードを読むまで分かりません
    # (test_kvs_generator.rb が見ています)。
    def load_constant(name, sym_name, error_code)
      device_table_lookup(sym_name)
      dest = global_reg_slot(name)
      if_else_block("Z1 = #{SYMBOL_KIND_CLASS}") do
        note "クラス名。実行時に作らないので番号を置くだけ"
        line "#{dest.value} = Z5   ' クラス番号"
        line "#{dest.tag} = #{TT_CLASS}"
      end
      if_else_block("Z1 = #{SYMBOL_KIND_BUILTIN_CLASS}") do
        note "組み込みクラス (Array / Hash)。番号を置くだけ"
        line "#{dest.value} = Z5   ' 組み込みクラス番号"
        line "#{dest.tag} = #{TT_BUILTIN_CLASS}"
      end
      if_else_block("Z1 = #{SYMBOL_KIND_GLOBAL}") do
        note "定数は値スロット。型タグごと写す"
        line "Z3 = Z6"
        copy_slot(from: slot_on(3), to: dest)
      end
      note "クラスでも定数でもないシンボルを定数として読もうとした"
      vm_error(error_code)
      end_block
      end_block
      end_block
    end

    # クラス本体を R[a] を self として実行する (OP_EXEC)
    #
    # **メソッド呼び出しと同じ経路です。** 窓を R[a] までずらすので、本体から
    # 見た R[0] が R[a] (そのクラス) になり、中の OP_TCLASS がそれを読みます。
    def exec_class_body(name, child_name, error_code, depth_code)
      child_irep_into(scratch_lo, child_name, error_code)
      line "Z5 = #{scratch_lo}   ' クラス本体の irep"
      push_frame(depth_code, "#{operand(name)} * #{SLOT_WORDS}",
                 outer: MemoryLayout::FRAME_NONE)
      line "#{state(layout.call_argc_addr)} = 0"
      switch_to_irep("Z5", depth_code)
      line "#{pc} = 0"
    end

    # R[a] = self (OP_LOADSELF)
    #
    # **self は R[0] です。** トップレベルでは main、クラス本体ではその
    # クラス、メソッドの中ではレシーバになります。
    def load_self(name)
      note "self は R[0]。クラス本体ではそのクラス"
      self_slot = devices.reg_slot([:reg_self, name], "0", z: Z_VALUE)
      dest = reg_slot(name)
      line "#{dest.value} = #{self_slot.value}"
      line "#{dest.tag} = #{self_slot.tag}"
    end

    # R[a] = self (OP_TCLASS)
    #
    # **クラス本体ではそのクラスになります。** OP_EXEC が窓をずらしているので
    # R[0] がそのクラスで、トップレベルでは main (TT_OBJECT の 0) です。
    def target_class(name)
      note "定義先は self。クラス本体ではそのクラス、トップレベルでは main"
      self_slot = devices.reg_slot([:reg_self, name], "0", z: Z_VALUE)
      dest = reg_slot(name)
      line "#{dest.value} = #{self_slot.value}"
      line "#{dest.tag} = #{self_slot.tag}"
    end

    # R[a] = R[a] の特異クラス (OP_SCLASS)
    #
    # **`def self.limit` と `class << self` がこれを出します。** 特異クラスは
    # ホストが番号を振ってクラス表に入れてあるので、読んで置き換えるだけです。
    # この後の `OP_DEF` はその行に入り、`Counter.limit` も同じ行を引きます。
    #
    # **トップレベルの `def self.` は main の行です。** self が
    # `TT_OBJECT` の 0 で届くので、ふつうの `def` と同じ 0 行目に入れます。
    def singleton_class_of(name, error_code)
      slot = reg_slot(name)
      dest = slot
      if_else_block("#{slot.tag} = #{TT_CLASS}") do
        note "クラス表 (クラス番号 => 特異クラスの番号)"
        line "Z3 = #{fixed_offset(layout.class_table_base)} + #{slot.word(0)}"
        line "Z5 = #{fixed_at(3)}   ' 特異クラスの番号"
        if_("Z5 = #{CLASS_SINGLETON_NONE}") do
          note "このクラスに def self. が無い"
          vm_error(error_code)
        end
        line "#{dest.value} = Z5"
        line "#{dest.tag} = #{TT_CLASS}"
      end
      if_else_block("#{slot.tag} = #{TT_OBJECT}") do
        note "main だけ。ふつうのオブジェクトは特異メソッドを持てない"
        if_("#{slot.word(0)} <> 0") { vm_error(error_code) }
        line "#{dest.value} = #{CLASS_MAIN}"
        line "#{dest.tag} = #{TT_CLASS}"
      end
      vm_error(error_code)
      end_block
      end_block
    end

    # メソッド表に symbols[b] = R[a+1] を登録する (OP_DEF)
    #
    # 名前はホスト側でユーザー定義メソッド ID に解決済みです。シンボル表は
    # irep ごとに別なので、ID を挟まないとどのエントリから呼んでも同じ
    # メソッドに行き着きません。
    def define_method(name, sym_name, error_code)
      method_table_lookup(sym_name)
      if_("Z4 <> #{SYMBOL_KIND_METHOD}") { vm_error(error_code) }
      line "Z3 = Z3 + 1"
      line "Z5 = #{fixed_at(3)}   ' ユーザー定義メソッドID"
      if_("Z5 = #{METHOD_ID_NONE}") do
        note "組み込みと同じ名前は再定義できない"
        vm_error(error_code)
      end
      body = reg_next_slot(name)
      if_("#{body.tag} <> #{TT_PROC}") { vm_error(error_code) }
      note "メソッド表 (クラス × 名前 => 本体の irep 番号)"
      class_row_into(6, name)
      line "Z3 = Z6 + Z5 + #{layout.offset_of(layout.method_table_base)} + Z#{Z_INSTANCE}"
      line "#{word_at(3)} = #{body.word(0)}"
      note "OP_DEF の戻り値はメソッド名の Symbol。トップレベルでは捨てられる"
      dest = reg_slot(name)
      line "#{dest.value} = #{operand(sym_name)}"
      line "#{dest.tag} = #{TT_SYMBOL}"
    end

    # R[a] = self.メソッド(R[a+1]..) (OP_SSEND)
    #
    # mruby は R[a] に self を置いてから OP_SEND と同じ経路に入ります。
    # 組み込みならその場で計算し、ユーザー定義ならフレームを積んで移ります。
    # self をレシーバ位置に置く (mruby の regs[a] = regs[0])
    #
    # **これだけが OP_SSEND の中身です。** あとは OP_SEND と同じ経路に入ります。
    # 呼ぶのは命令の取り込みで、オペランドはまだ読めないので覗くだけです。
    def move_self_to_receiver(name)
      note "self をレシーバ位置に置く (mruby の regs[a] = regs[0])"
      self_slot = devices.reg_slot([:reg_self, name], "0", z: Z_VALUE)
      dest = reg_slot(name)
      line "#{dest.value} = #{self_slot.value}"
      line "#{dest.tag} = #{self_slot.tag}"
    end

    # ユーザー定義メソッドへ移る
    def call_user_method(name, argc_name, unknown_code, depth_code)
      if_("Z6 = #{METHOD_ID_NONE}") do
        note "組み込みでもユーザー定義でもない"
        vm_error(unknown_code)
      end
      class_row_into(7, name, singleton: true, unknown_code: unknown_code)
      line "Z3 = Z7 + Z6 + #{layout.offset_of(layout.method_table_base)} + Z#{Z_INSTANCE}"
      line "Z5 = #{word_at(3)}   ' 本体の irep 番号"
      if_("Z5 = #{METHOD_UNDEFINED}") do
        note "まだ def が実行されていない"
        vm_error(unknown_code)
      end

      push_frame(depth_code, "#{operand(name)} * #{SLOT_WORDS}",
                 outer: MemoryLayout::FRAME_NONE)
      line "#{state(layout.call_argc_addr)} = #{operand(argc_name)}"
      switch_to_irep("Z5", depth_code)
      line "#{pc} = 0"
    end

    # 戻り先を呼び出しスタックに積み、レジスタ窓をずらす
    #
    # shift はレジスタ窓を進める量 (呼び出しなら R[a] まで)。呼ばれた側の R[0] が
    # 呼んだ側の R[a] になるため、戻り値の受け渡しが要りません。
    # outer は上位の変数を辿る鎖。メソッドは上位を見ないので FRAME_NONE です。
    def push_frame(depth_code, shift, outer:, kind: MemoryLayout::FRAME_KIND_CALL)
      if_("#{state(layout.frame_sp_addr)} >= #{layout.max_frames}") do
        note "呼び出しが深すぎる。PLC はメモリ固定なので上限で止めるしかない"
        vm_error(depth_code)
      end
      note "戻り先を積む"
      line "Z3 = #{frame_expr(state(layout.frame_sp_addr))}"
      { MemoryLayout::FRAME_RETURN_PC   => pc,
        MemoryLayout::FRAME_RETURN_IREP => state(layout.cur_irep_addr),
        MemoryLayout::FRAME_RETURN_BASE => state(layout.reg_base_addr),
        MemoryLayout::FRAME_OUTER       => outer,
        MemoryLayout::FRAME_KIND        => kind }.each do |field, value|
        line "#{word_at(3, field)} = #{value}"
      end
      note "レジスタ窓をずらす。呼ばれた側の R[0] が呼んだ側の R[a]"
      line "#{state(layout.reg_base_addr)} = #{state(layout.reg_base_addr)} + #{shift}"
      line "#{word_at(3, MemoryLayout::FRAME_OWN_BASE)} = " \
           "#{state(layout.reg_base_addr)}   ' このフレームの窓 (OP_GETUPVAR が見る)"
      line "#{state(layout.frame_sp_addr)} = #{state(layout.frame_sp_addr)} + 1"
    end

    # R[a] = :name (OP_LOADSYM)
    #
    # 値はシンボル表の 2 ワード目 (ホストが名前ごとに振った通し番号) です。
    # 索引をそのまま使うと irep をまたいで同じ名前が別物になります。
    def load_symbol(name, sym_name, error_code)
      method_table_lookup(sym_name)
      if_("Z4 <> #{SYMBOL_KIND_METHOD}") do
        note "デバイス名や変数名はシンボルとして扱えない"
        vm_error(error_code)
      end
      line "Z3 = Z3 + 1"
      line "Z6 = #{fixed_at(3)}   ' シンボルの通し番号"
      dest = reg_slot(name)
      line "#{dest.value} = Z6"
      line "#{dest.tag} = #{TT_SYMBOL}"
    end

    # --- 配列 ---

    # R[dest] = [R[first] .. R[first+count-1]] (OP_ARRAY / OP_ARRAY2)
    #
    # 実体は配列プールのスロットに置き、レジスタにはスロット番号だけを
    # 入れます。スロットは順に渡して返しません。使い切ったら止まります。
    #
    # --- 配列プールの確保 ---
    #
    # **確保はこの 4 つを通します。** 以前は 9 箇所が同じ 3 行を書いていて、
    # 回収 (GC) を入れるなら 9 箇所に同じものを展開することになっていました
    # ([簡易 GC](../doc/gc.md))。
    #
    # いまは案 2 (順に渡して返さない) なので中身は変わりません。
    #
    #   alloc_check         空きがあるか。無ければ止まる
    #   alloc_check_pair    2 つ要るとき (ハッシュ)
    #   alloc_header_into   取るスロットの見出しのアドレスを Z に載せる
    #   alloc_commit        スロット番号と型タグを入れ、ARRAY_SP を進める
    #
    # **使う Z は引数です。** 確保の場所ごとに空いている Z が違い、共通には
    # できません。文字列の作業場所を VM 状態に置いてあるのと同じ事情です。

    def array_sp    = state(layout.array_sp_addr)
    def gc_found    = state(layout.gc_found_addr)
    def gc_slot     = state(layout.gc_slot_addr)
    def gc_tag      = state(layout.gc_tag_addr)
    def gc_saved_z6 = state(layout.gc_saved_z6_addr)
    def gc_saved_z7 = state(layout.gc_saved_z7_addr)
    def gc_changed  = state(layout.gc_changed_addr)
    def gc_pinned   = state(layout.gc_pinned_addr)
    def gc_pass     = state(layout.gc_pass_addr)
    def gc_header   = state(layout.gc_header_addr)
    def gc_elem     = state(layout.gc_elem_addr)
    def gc_limit    = state(layout.gc_limit_addr)
    def gc_cursor   = state(layout.gc_cursor_addr)

    # これから使うスロットを決める。**空き表から配り、尽きたときだけ走査する**
    #
    # **走査は確保ごとではありません。** 前の走査で印の付かなかった枠を順に
    # 配り、配り切ったときに初めてもう一度走査します。`ARRAY_SP` は一度上限に
    # 届くと戻らないので、ここを「毎回走査」にすると確保のたびに全走査が
    # 乗ります — 実機で 1 スキャンが 5-10 倍になります (doc/gc.md)。
    #
    # **走査のあとに死んだものは次の走査まで空きません。** 安全側に外すだけで、
    # 生きているものを配ることはありません。プールを指す参照は確保でしか
    # 生まれないので、空き表が古くなっても指されている枠は入ってきません。
    def alloc_check(error_code)
      note "プールの空きスロットを決める"
      if_else_block("#{array_sp} >= #{layout.max_arrays}") do
        note "順に渡すぶんは尽きた。前の走査が残した空き表から配る"
        gc_take_free
        if_("#{gc_found} >= #{layout.max_arrays}") do
          note "空き表も尽きた。**ここで初めて走査する**"
          collect_pool
          gc_take_free
          if_("#{gc_found} >= #{layout.max_arrays}") do
            note "全スロットが生きている。回収しても足りない"
            vm_error(error_code)
          end
        end
      end
      note "まだ順に渡せる"
      line "#{gc_found} = #{array_sp}"
      end_block
    end

    def alloc_header_into(z)
      line "Z#{z} = #{gc_found} * #{layout.array_slot_words} + " \
           "#{block_offset(layout.array_pool_base)}"
    end

    # offset はスロット番号に足す数。**オブジェクトだけ +1 します** —
    # 値 0 がトップレベルの self (main) なので、スロット 0 と区別が付きません
    def alloc_commit(slot, type_tag, offset: 0)
      suffix = offset.zero? ? "" : " + #{offset}"
      comment = offset.zero? ? "スロット番号" : "スロット番号 + #{offset}"
      line "#{slot.value} = #{gc_found}#{suffix}   ' #{comment}"
      line "#{slot.tag} = #{type_tag}"
      alloc_bump
    end

    # **順に渡したぶんだけ ARRAY_SP を進めます。** 回収で返ってきたスロットは
    # ARRAY_SP より手前なので動かしません。
    #
    # **1 つの命令で 2 つ取るときは 1 つめの直後に呼びます** (ハッシュ)。
    # 進めないままだと 2 つめが同じスロットを受け取ります。
    def alloc_bump
      note "順に渡したぶんだけ進める。回収で返ってきたスロットでは進めない"
      if_("#{gc_found} = #{array_sp}") { line "#{array_sp} = #{array_sp} + 1" }
    end

    # --- 回収 (GC) ---
    #
    # **使い切ったときだけ走ります。** 生きているスロットに印を付け、印の
    # 付かなかったものを 1 つ返します。見つからなければ呼ぶ側が止めます。
    # 案 2 (順に渡して返さない) と意味は変わりません — エラーで止まっていた
    # ところが止まらなくなるだけです (doc/heap.md)。
    #
    # **ルートからの直接参照だけでは足りません。** オブジェクトのインスタンス
    # 変数・ハッシュの要素・入れ子の配列はプールの中から他のスロットを指す
    # ので、印の付いたスロットの中身も辿ります。辿らないと生きているものを
    # 回収し、**エラーも出さずに値が変わります** (doc/gc.md)。
    #
    # **Z6 と Z7 を借りて返します。** 確保の場所ごとに空いている Z が違う
    # ため、ここで退避・復元します (文字列が Z3 を借りるのと同じ手)。
    def collect_pool
      note "--- 回収 (使い切ったときだけ走る) ---"
      note "アドレスを載せる Z を 2 本借りる。確保の場所ごとに空きが違う"
      line "#{gc_saved_z6} = Z6"
      line "#{gc_saved_z7} = Z7"

      gc_clear_marks
      gc_mark_roots
      gc_propagate

      note "**印はここから空き表になる。** しおりを先頭へ戻す"
      line "#{gc_cursor} = 0"

      note "借りた Z を返す"
      line "Z6 = #{gc_saved_z6}"
      line "Z7 = #{gc_saved_z7}"
    end

    # 印を消す。**見出しの予備ワードを使う** (+0 は要素数なので触れない)
    def gc_clear_marks
      note "印と走査済みを消す"
      line "FOR #{gc_slot} = 0 TO #{layout.max_arrays - 1}"
      indent
      gc_slot_header_into(6)
      line "#{word_at(6, MemoryLayout::SLOT_MARK)} = 0"
      line "#{word_at(6, MemoryLayout::SLOT_SCANNED)} = 0"
      dedent
      line "NEXT"
    end

    # 到達性を伝播する
    #
    # **印の付いたスロットの中身も辿ります。** オブジェクトのインスタンス
    # 変数・ハッシュの要素・入れ子の配列が、プールの中から他のスロットを
    # 指すためです。ここが無いと生きているものを回収します。
    #
    # **印が増えなくなるまで回します。** 1 周で届かないのは、番号の小さい
    # スロットが大きいスロットから指されている形です。走査済みの印がある
    # ので同じスロットを 2 度は見ず、**最悪 max_arrays 周**で止まります。
    def gc_propagate
      note "到達性を伝播する。印の付いたスロットの中身も辿る"
      note "**印が増えなくなったら空回りします。** 最悪 #{layout.max_arrays} 周"
      note "**BREAK は使いません。** 命令ループの BREAK と違って内側の FOR を"
      note "抜けるだけですが、エラーの BREAK と見分けが付かなくなります"
      note "ルート走査で印が付いているので 1 周は回す"
      line "#{gc_changed} = 1"
      line "FOR #{gc_pass} = 0 TO #{layout.max_arrays - 1}"
      indent
      if_("#{gc_changed} <> 0") do
        line "#{gc_changed} = 0"
        line "FOR #{gc_slot} = 0 TO #{layout.max_arrays - 1}"
        indent
        gc_scan_one
        dedent
        line "NEXT"
      end
      dedent
      line "NEXT"
    end

    # 印の付いたスロット 1 つの中身を辿る
    def gc_scan_one
      gc_slot_header_into(6)
      note "見出しのアドレスを覚える。印を付けるときに Z6 が壊れる"
      line "#{gc_header} = Z6"
      line "#{gc_tag} = #{word_at(6, MemoryLayout::SLOT_MARK)}"
      if_("#{gc_tag} <> 0") do
        if_("#{word_at(6, MemoryLayout::SLOT_SCANNED)} = 0") do
          line "#{word_at(6, MemoryLayout::SLOT_SCANNED)} = 1"
          note "文字列の中身はバイト列。辿らない"
          if_("#{gc_tag} <> #{TT_STRING}") do
            if_else_block("#{gc_tag} = #{TT_OBJECT}") do
              note "インスタンス変数は容量いっぱい使う"
              line "#{gc_limit} = #{layout.max_array_len}"
            end
            note "配列は要素数まで"
            line "#{gc_limit} = #{word_at(6, MemoryLayout::ARRAY_LENGTH)}"
            end_block
            note "**要素数 0 では 1 つも見ない。** 書いていない要素を値スロットと"
            note "して読むと、前に入っていた文字列のバイト列が型タグに見え、"
            note "プールの外へ印を書きに行くことがある"
            note "符号なしなので 0 - 1 が 65535 になるのも同じ理由で避ける"
            if_("#{gc_limit} > 0") do
              line "#{gc_limit} = #{gc_limit} - 1"
              note "要素は値スロットの並び。ルートと同じ手で印を付ける"
              line "FOR #{gc_elem} = 0 TO #{gc_limit}"
              indent
              line "Z7 = #{gc_header} + #{MemoryLayout::ARRAY_HEADER_WORDS} + " \
                   "#{gc_elem} * #{SLOT_WORDS}"
              gc_mark_from_slot
              dedent
              line "NEXT"
            end
          end
        end
      end
    end

    # ルート走査
    #
    # **レジスタと汎用グローバルは同じ値スロットの並びです。** 1 つの FOR で
    # 回し、番号で先頭を切り替えます。間にある呼び出しスタックとメソッド表は
    # 値スロットではないので、まとめて舐めるとタグに見える値を拾います。
    #
    # **レジスタは窓ではなく全部見ます。** 窓の外に残っている外側のフレームの
    # 値も、戻ったときに使うので生きています。
    def gc_mark_roots
      note "ルート。レジスタ全 #{layout.max_regs} 個と汎用グローバル #{layout.max_globals} 個"
      note "**窓ではなく物理的な全レジスタ。** 外側のフレームの値も生きている"
      line "FOR #{gc_slot} = 0 TO #{layout.max_regs + layout.max_globals - 1}"
      indent
      if_else_block("#{gc_slot} < #{layout.max_regs}") do
        line "Z7 = #{gc_slot} * #{SLOT_WORDS} + #{block_offset(layout.reg_file_base)}"
      end
      line "Z7 = (#{gc_slot} - #{layout.max_regs}) * #{SLOT_WORDS} + " \
           "#{block_offset(layout.general_global_base)}"
      end_block
      gc_mark_from_slot
      dedent
      line "NEXT"

      note "確保してレジスタへ書くまでのスロット。**まだどこからも届かない**"
      note "1 つの命令で 2 つ取るところ (ハッシュ) で要る。0 なら無し"
      if_("#{gc_pinned} > 0") do
        gc_mark_slot("#{gc_pinned} - 1", TT_ARRAY)
      end
    end

    # Z7 の値スロットが指しているスロットに印を付ける
    #
    # **プールを指す型タグは TT_STRING から TT_OBJECT まで連続しています。**
    # 範囲に入っているかを 1 つの条件で見ます (`in_range`)。
    #
    # **ここが回収の中でいちばん数の多い場所です。** 確保のたびに展開されるので、
    # 入れ子をほどいた 2 行が 1 ファイルに何十回も効きます。
    def gc_mark_from_slot
      line "#{gc_tag} = #{word_at(7, SLOT_TYPE_OFFSET)}"
      if_(in_range(gc_tag, TT_STRING, TT_OBJECT)) do
        chain_head(true, "#{gc_tag} = #{TT_HASH}")
        indent
        note "鍵と値で 2 本。**どちらも配列として印を付ける。**"
        note "中身が値スロットの並びで、読み方はふつうの配列と同じ"
        gc_mark_slot(word_at(7, SLOT_VALUE_OFFSET), TT_ARRAY)
        gc_mark_slot(word_at(7, SLOT_VALUE_OFFSET + 1), TT_ARRAY)
        dedent
        chain_head(false, "#{gc_tag} = #{TT_OBJECT}")
        indent
        note "**値は スロット + 1。** 0 は main でスロットを持たない"
        if_("#{word_at(7, SLOT_VALUE_OFFSET)} > 0") do
          gc_mark_slot("#{word_at(7, SLOT_VALUE_OFFSET)} - 1", TT_OBJECT)
        end
        dedent
        line "ELSE"
        indent
        note "文字列と配列。値がそのままスロット番号"
        gc_mark_slot(word_at(7, SLOT_VALUE_OFFSET), gc_tag)
        dedent
        line "END IF"
      end
    end

    # スロット番号 number の見出しに印 (型タグ) を書く
    #
    # **まだ印の無いものにだけ書きます。** 付いている印を上から書くと、
    # ハッシュ経由で配列として印を付けたものを別の型に変えてしまいます。
    # 新しく付いたときだけ `GC_CHANGED` を立て、伝播を続けるかの判断にします。
    def gc_mark_slot(number, type_tag)
      line "Z6 = (#{number}) * #{layout.array_slot_words} + " \
           "#{block_offset(layout.array_pool_base)}"
      if_("#{word_at(6, MemoryLayout::SLOT_MARK)} = 0") do
        line "#{word_at(6, MemoryLayout::SLOT_MARK)} = #{type_tag}"
        line "#{gc_changed} = 1"
      end
    end

    # 空き表から 1 つ配る (印の付かなかったスロットを 1 つ探す)
    #
    # **しおりから先だけ見ます。** 配る順は増える一方なので、しおりより手前に
    # 空きは残っていません (生きているか、配ったか)。0 から舐め直すと
    # `max_arrays` 枠ぶんの検査が確保のたびに乗ります — **i8080 ではこれが
    # 2 番目の山でした** (902 → 607 ms)。
    #
    # **番号の小さいほうから取ります。** 入れ子は内側が先に確保されて小さい
    # 番号になるので、その並びを崩さないほうが到達性の伝播が 1 周で済みます。
    #
    # **BREAK は使いません。** 見つけたかどうかの比較で足りるので、FOR を
    # 抜ける命令の機種差を持ち込まずに済みます。
    #
    # **Z6 を借りて返します。** 走査の外からも呼ぶので、ここでも退避します。
    # 走査のすぐ後に呼ぶぶんは退避が二重になりますが、入れ子ではないので
    # (走査が先に返している) 同じ退避先を使い回せます。
    def gc_take_free
      note "空き表から配る。#{layout.max_arrays} なら尽きた印"
      line "#{gc_found} = #{layout.max_arrays}"
      note "アドレスを載せる Z を 1 本借りる"
      line "#{gc_saved_z6} = Z6"
      note "しおりが上限なら空き表は空。FOR の始点が終点を越えないようにする"
      if_("#{gc_cursor} < #{layout.max_arrays}") do
        line "FOR #{gc_slot} = #{gc_cursor} TO #{layout.max_arrays - 1}"
        indent
        note "見出しのアドレスは毎周載せる。見つかった後も載せるが、Z6 は返す"
        gc_slot_header_into(6)
        note "**まだ見つかっていない** かつ **印が無い**。2 つを AND で 1 つの IF に"
        if_("(#{gc_found} >= #{layout.max_arrays}) AND " \
            "(#{word_at(6, MemoryLayout::SLOT_MARK)} = 0)") do
          line "#{gc_found} = #{gc_slot}"
        end
        dedent
        line "NEXT"
      end
      note "しおりを次へ。見つからなければ上限の先 = 空き表は空"
      line "#{gc_cursor} = #{gc_found} + 1"
      note "借りた Z を返す"
      line "Z6 = #{gc_saved_z6}"
    end

    # 走査中のスロット (GC_SLOT) の見出しのアドレスを Z に載せる
    def gc_slot_header_into(z)
      line "Z#{z} = #{gc_slot} * #{layout.array_slot_words} + " \
           "#{block_offset(layout.array_pool_base)}"
    end

    # OP_ARRAY は dest と first が同じレジスタなので、**要素を写し終えて
    # から R[dest] を書きます。**
    def new_array(dest_name, first_name, count_name, error_code)
      alloc_check(error_code)
      if_("#{operand(count_name)} > #{layout.max_array_len}") do
        note "1 スロットの容量を超える要素数"
        vm_error(error_code)
      end
      note "スロットの見出し"
      alloc_header_into(2)
      line "#{word_at(2, MemoryLayout::ARRAY_LENGTH)} = #{operand(count_name)}"
      note "要素を写す。要素数 0 (空配列) では引き算もしない"
      note "EM は16ビット符号なしのため、0 - 1 は 65535 になり得る"
      if_("#{operand(count_name)} > 0") do
        line "Z3 = #{operand(count_name)} - 1"
        line "FOR Z4 = 0 TO Z3"
        indent
        line "Z5 = (#{operand(first_name)} + Z4) * #{SLOT_WORDS} + #{reg_offset}"
        line "Z6 = Z4 * #{SLOT_WORDS} + Z2 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        src = slot_on(5)
        element = slot_on(6)
        line "#{element.value} = #{src.value}"
        line "#{element.tag} = #{src.tag}"
        dedent
        line "NEXT"
      end
      dest = reg_slot(dest_name)
      alloc_commit(dest, TT_ARRAY)
    end

    # 既に Z に載っている先頭アドレスを値スロットとして扱う
    #
    # レジスタ番号から作るのと違い、Z を計算する行は出しません。呼ぶ側が FOR の中などで
    # 自分で載せた場合に使います。
    def slot_on(z) = devices.slot_on(z)

    # --- 文字列 ---
    #
    # 実体は配列プールのスロットです。見出しの後ろに **1 ワード 2 バイト、
    # 先の文字が上位バイト**で詰めます。KV の文字列デバイスと同じ並びなので、
    # デバイスとの行き来がワード単位の写しで済みます。
    #
    # バイト列は変換しません。ソースの文字コードがそのままデバイスへ出ます。

    # R[a] = pool[b] の複製 (OP_STRING)
    #
    # **毎回複製します。** Ruby の文字列は変更できるので、同じリテラルを 2 回
    # 書けば別のものです。リテラルを書くたびにスロットを 1 つ使います。
    def new_string(name, pool_name, error_code)
      src = pool_slot(pool_name)
      note "文字列は値スロットに入らない。位置とバイト数だけが入っている"
      line "Z3 = #{src.word(0)}   ' 文字列領域の位置 (ワード)"
      line "Z4 = #{src.word(1)}   ' バイト数"
      alloc_check(error_code)
      if_("Z4 > #{layout.max_string_bytes}") do
        note "1 スロットに収まらない (ホストでも見ているが念のため)"
        vm_error(error_code)
      end
      note "スロットの見出しはバイト数"
      alloc_header_into(5)
      line "#{word_at(5, MemoryLayout::ARRAY_LENGTH)} = Z4"
      note "ワード単位で写す。並びが同じなので詰め替えは要らない"
      note "奇数バイトのときは最後のワードの下位バイトが 0 になる"
      line "Z6 = (Z4 + 1) / 2   ' ワード数"
      if_("Z6 > 0") do
        line "Z6 = Z6 - 1"
        line "FOR Z7 = 0 TO Z6"
        indent
        line "Z8 = Z7 + Z3 + #{fixed_offset(layout.string_pool_base)}"
        line "Z2 = Z7 + Z5 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        line "#{word_at(2, 0)} = #{fixed_at(8, 0)}"
        dedent
        line "NEXT"
      end
      dest = reg_slot(name)
      alloc_commit(dest, TT_STRING)
    end

    # --- 文字列の中身を比べる ---
    #
    # スロット番号だけを比べると、同じ内容が別のスロットにあるときに
    # 等しくなりません。**Ruby の文字列は中身で比べます。**
    #
    # 並びが揃っている (1 ワード 2 バイト、奇数バイトの余りは 0) ので、
    # バイト数が同じならワード単位で比べられます。回数はバイト数の半分です。

    def str_index = state(layout.str_index_addr)
    def str_flag  = state(layout.str_flag_addr)
    def str_temp  = state(layout.str_temp_addr)
    def str_limit = state(layout.str_limit_addr)
    def str_saved_z = state(layout.str_saved_z_addr)
    def str_count     = state(layout.str_count_addr)
    def str_skip      = state(layout.str_skip_addr)
    def str_target    = state(layout.str_target_addr)
    def str_found     = state(layout.str_found_addr)
    def str_found_end = state(layout.str_found_end_addr)

    # 探している文字が無いことを表す番号 (16ビットに収まる最大値)
    #
    # 文字数を数えるだけのときに置きます。文字列は max_string_bytes バイトまで
    # なので、この番号が本物の文字番号とぶつかることはありません。
    STR_NO_TARGET = 65535

    # **この機種で使う番号。** 三菱の INT は符号付きなので上限が違います
    def str_no_target = dialect.word_sentinel

    # 位置 position のバイトを Z7 に取り出す (Z4 が文字列スロットの見出し)
    #
    # 1 ワード 2 バイトで**先の文字が上位**なので、偶数の位置は上位バイト、
    # 奇数の位置は下位バイトです。Z8 を作業に使います。
    def string_byte_into_z7(position)
      line "Z8 = #{position} / 2"
      line "Z7 = Z8 + Z4 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
      line "Z7 = #{word_at(7, 0)}"
      devices.split_word_bytes(low: 7, high: 8)
      if_("#{position} - (#{position} / 2) * 2 = 0") do
        line "Z7 = Z8   ' 偶数の位置は上位バイト"
      end
    end

    # 文字の切れ目を先頭から数える
    #
    # 入力  Z4         文字列スロットの見出し
    #       str_target 探している文字の番号 (STR_NO_TARGET なら数えるだけ)
    # 出力  str_limit     バイト数
    #       str_count     文字数
    #       str_found     探している文字の先頭バイト (無ければ str_limit)
    #       str_found_end その次の文字の先頭バイト
    #
    # `"あ".length` は Ruby では 1 です。**バイト数ではなく文字数**を返すため、
    # バイト列を 1 回なめて切れ目を数えます。同じ走査で `s[i]` の位置も出ます。
    #
    # **Shift_JIS は自己同期しません。** 後続バイトの範囲が ASCII と重なるので、
    # バイト 1 つを見ても先導か後続か分かりません。必ず先頭から走査します。
    #
    # 作業に Z6・Z7・Z8 を使います。**Z6 は FOR の上限**なので中で触れません。
    def scan_string_characters
      note "文字の切れ目を先頭から数える。バイト列は 1 回だけなめる"
      line "#{str_limit} = #{word_at(4, MemoryLayout::ARRAY_LENGTH)}   ' バイト数"
      line "#{str_count} = 0"
      line "#{str_skip} = 0"
      line "#{str_found} = #{str_limit}   ' 見つからなければバイト数のまま"
      line "#{str_found_end} = #{str_limit}"
      if_("#{str_limit} > 0") do
        line "Z6 = #{str_limit}"
        line "Z6 = Z6 - 1"
        line "FOR #{str_index} = 0 TO Z6"
        indent
        string_byte_into_z7(str_index)
        char_head_flag(str_skip)
        if_("#{str_flag} = 1") do
          if_("#{str_target} <= #{layout.max_string_bytes}") do
            note "探している文字なら位置を控える。次の切れ目がその文字の終わり"
            if_("#{str_count} = #{str_target}") { line "#{str_found} = #{str_index}" }
            line "Z7 = #{str_target} + 1"
            if_("#{str_count} = Z7") { line "#{str_found_end} = #{str_index}" }
          end
          line "#{str_count} = #{str_count} + 1"
        end
        dedent
        line "NEXT"
      end
    end

    # Z7 のバイトが文字の先頭なら str_flag に 1、文字の途中なら 0 を置く
    #
    # carry は**先導バイトを越えた印**です (Shift_JIS だけで使います)。
    # 走査の前に 0 を入れてから、位置を 1 つずつ進めながら呼びます。
    #
    # **Shift_JIS は自己同期しません。** 後続バイトの範囲が ASCII と重なるので、
    # バイト 1 つを見ても先導か後続か分かりません。必ず先頭から走査します。
    def char_head_flag(carry)
      note "この位置が文字の先頭かどうか"
      line "#{str_flag} = 1"
      line "IF #{state(layout.str_encoding_addr)} = #{ENCODING_UTF8} THEN"
      indent
      note "継続バイト (10xxxxxx) は文字の途中"
      if_("(Z7 >= 128) AND (Z7 < 192)") { line "#{str_flag} = 0" }
      dedent
      line "ELSE IF #{state(layout.str_encoding_addr)} = #{ENCODING_SJIS} THEN"
      indent
      if_else_block("#{carry} = 1") do
        note "先導バイトの次は後続バイト"
        line "#{str_flag} = 0"
        line "#{carry} = 0"
      end
      note "先導バイト (0x81-0x9F, 0xE0-0xEF) なら次のバイトは後続"
      if_(in_range("Z7", 129, 159)) { line "#{carry} = 1" }
      if_(in_range("Z7", 224, 239)) { line "#{carry} = 1" }
      end_block
      dedent
      line "END IF"
      note "ASCII はどのバイトも文字の先頭なので何も見ない"
    end

    # スロット番号の式からスロットの見出しを Z3 に置く
    def string_slot_into_z3(slot_number)
      line "Z3 = #{slot_number}"
      line "Z3 = Z3 * #{layout.array_slot_words} + #{block_offset(layout.array_pool_base)}"
    end

    # 2 つの文字列の中身が同じなら str_flag に 1、違えば 0 を置く
    #
    # **Z3 を借りて返します。** アドレスの計算にインデックスレジスタが要りますが、
    # `OP_SETIDX` は Z3 に書き込む値を載せているため、勝手に潰せません。
    # 借りるのは 1 本だけで、残りの作業は VM 状態の空きワードで行います。
    # FOR のループ変数もデバイスにできるので、これで足ります。
    def compare_string_content(x_value, y_value)
      note "文字列は中身で比べる。スロット番号ではない"
      note "Z3 を借りる。返すまでの間に呼ぶ側の値を壊さないため"
      line "#{str_saved_z} = Z3"
      line "#{str_flag} = 0"
      string_slot_into_z3(x_value)
      line "#{str_temp} = #{word_at(3, MemoryLayout::ARRAY_LENGTH)}   ' バイト数"
      string_slot_into_z3(y_value)
      if_("#{str_temp} = #{word_at(3, MemoryLayout::ARRAY_LENGTH)}") do
        note "バイト数が同じ。ここから中身を見る"
        line "#{str_flag} = 1"
        line "#{str_limit} = #{str_temp} + 1"
        line "#{str_limit} = #{str_limit} / 2   ' ワード数"
        if_("#{str_limit} > 0") do
          line "#{str_limit} = #{str_limit} - 1"
          line "FOR #{str_index} = 0 TO #{str_limit}"
          indent
          string_slot_into_z3(x_value)
          line "Z3 = #{str_index} + Z3 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
          line "#{str_temp} = #{word_at(3, 0)}"
          string_slot_into_z3(y_value)
          line "Z3 = #{str_index} + Z3 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
          if_("#{str_temp} <> #{word_at(3, 0)}") { line "#{str_flag} = 0" }
          dedent
          line "NEXT"
        end
      end
      note "借りた Z3 を返す"
      line "Z3 = #{str_saved_z}"
    end

    # --- 文字列の継ぎ足し ---

    # 文字列スロットの見出しを Z に置く
    def string_header_into(z, slot_number)
      line "Z#{z} = #{slot_number}"
      line "Z#{z} = Z#{z} * #{layout.array_slot_words} + " \
           "#{block_offset(layout.array_pool_base)}"
    end

    # Z3 の文字列の後ろへ Z4 の文字列を継ぎ足す
    #
    # 長さは scratch32 (継ぎ足す先) と scratch32_b (継ぎ足す元) に置いてから
    # 呼びます。**Z1・Z2 は使いません。** 呼ぶ側がレジスタを載せたままのため、
    # 作業には Z5-Z8 と VM 状態の空きワードを使います。
    #
    # 継ぎ足す先の長さが奇数だとワードの途中から始まるので、**バイト単位**で
    # 書きます。偶数の位置に書くときは下位バイトを 0 にしておき、次のバイトか
    # 詰め物がそこに入ります。
    #
    # source_offset を渡すと、継ぎ足す元の**その位置から**写します
    # (`s[i]` が 1 文字だけを取り出すときに使います)。
    def append_string_bytes(source_offset: nil)
      if_("#{scratch32_b} > 0") do
        line "Z6 = #{scratch32_b}"
        line "Z6 = Z6 - 1"
        line "FOR Z5 = 0 TO Z6"
        indent
        note "継ぎ足す元のバイトを 1 つ取り出す"
        from = "Z5"
        if source_offset
          line "#{str_skip} = #{source_offset} + Z5   ' 元の位置"
          from = str_skip
        end
        line "Z7 = #{from} / 2"
        line "Z8 = Z7 + Z4 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        line "Z8 = #{word_at(8, 0)}"
        line "Z7 = Z7 * 2"
        if_else_block("#{from} = Z7") do
          note "偶数の位置は上位バイト"
          devices.high_byte_of("Z8")
        end
        note "奇数の位置は下位バイト"
        devices.low_byte_of("Z8", 7)
        end_block
        note "書き先の位置 (継ぎ足す先の長さ + 何バイト目か)"
        line "#{str_temp} = #{scratch32} + Z5"
        line "Z7 = #{str_temp}"
        line "Z7 = Z7 / 2"
        line "Z7 = Z7 + Z3 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        line "#{str_limit} = #{str_temp} / 2"
        line "#{str_limit} = #{str_limit} * 2"
        if_else_block("#{str_temp} = #{str_limit}") do
          note "偶数。下位バイトは 0 にしておく (次のバイトか詰め物が入る)"
          line "#{word_at(7, 0)} = Z8 * 256"
        end
        note "奇数。上位バイトを残して下位に入れる"
        line "#{str_limit} = #{word_at(7, 0)}"
        devices.high_byte_of(str_limit)
        line "#{word_at(7, 0)} = #{str_limit} * 256 + Z8"
        end_block
        dedent
        line "NEXT"
      end
      note "長さを更新する"
      line "#{scratch32} = #{scratch32} + #{scratch32_b}"
      line "#{word_at(3, MemoryLayout::ARRAY_LENGTH)} = #{scratch32}"
    end

    # R[a] = R[a] + R[a+1] (OP_STRCAT)。**継ぎ足す先をそのまま伸ばす**
    def concat_string(name, type_code, heap_code)
      dest = reg_slot(name)
      src = reg_next_slot(name)
      if_("#{dest.tag} <> #{TT_STRING}") { vm_error(type_code) }
      append_string_slots(dest, src, type_code, heap_code)
    end

    # dest の後ろへ src を継ぎ足す。dest が文字列であることは呼ぶ側で確かめる
    def append_string_slots(dest, src, type_code, heap_code)
      if_("#{src.tag} <> #{TT_STRING}") { vm_error(type_code) }
      string_header_into(3, dest.value)
      string_header_into(4, src.value)
      line "#{scratch32} = #{word_at(3, MemoryLayout::ARRAY_LENGTH)}"
      line "#{scratch32_b} = #{word_at(4, MemoryLayout::ARRAY_LENGTH)}"
      note "1 スロットに収まること"
      line "Z5 = #{scratch32} + #{scratch32_b}"
      if_("Z5 > #{layout.max_string_bytes}") { vm_error(heap_code) }
      append_string_bytes
    end

    # R[a] = R[a] + R[a+1] を新しいスロットに作る (文字列の +)
    def add_strings(dest, rhs, heap_code)
      alloc_check(heap_code)
      string_header_into(4, dest.value)
      line "#{scratch32} = #{word_at(4, MemoryLayout::ARRAY_LENGTH)}"
      string_header_into(5, rhs.value)
      line "#{scratch32_b} = #{word_at(5, MemoryLayout::ARRAY_LENGTH)}"
      note "1 スロットに収まること"
      line "Z6 = #{scratch32} + #{scratch32_b}"
      if_("Z6 > #{layout.max_string_bytes}") { vm_error(heap_code) }

      note "新しいスロットへ左側をワード単位で写す。並びが同じなのでそのまま"
      alloc_header_into(3)
      line "#{word_at(3, MemoryLayout::ARRAY_LENGTH)} = #{scratch32}"
      line "#{str_limit} = #{scratch32} + 1"
      line "#{str_limit} = #{str_limit} / 2"
      if_("#{str_limit} > 0") do
        line "#{str_limit} = #{str_limit} - 1"
        line "FOR #{str_index} = 0 TO #{str_limit}"
        indent
        line "Z7 = #{str_index} + Z4 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        line "Z8 = #{str_index} + Z3 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        line "#{word_at(8, 0)} = #{word_at(7, 0)}"
        dedent
        line "NEXT"
      end

      note "右側を継ぎ足す。Z4 を継ぎ足す元にする"
      line "Z4 = Z5"
      append_string_bytes

      alloc_commit(dest, TT_STRING)
    end

    # R[a] = R[a].sub(R[a+1], R[a+2])。**最初の 1 か所だけ**を置き換える
    #
    # 正規表現は扱いません (`Regexp` が無いため)。引数は文字列 2 つです。
    #
    # **探すのと組み立てるのを 2 段に分けます。** `vm_error` は BREAK なので
    # FOR の中では使えません (内側のループを抜けるだけです)。長さの検査を
    # 走査の外に置くために、先に位置だけを求めます。
    #
    # 組み立ては `+` と同じ継ぎ足しのヘルパーを 3 回呼ぶだけです —
    # **前半・置く文字列・後半**。見つからなければ元の写しを返します
    # (Ruby と同じく、元は変わりません)。
    #
    # 作業に使う VM 状態のワード (**継ぎ足しが潰すものは避ける**):
    #   str_saved_z   置く文字列のスロット番号 (**Z3 を潰す前に控える**)
    #   str_count     元のバイト数
    #   str_target    探す長さ → 位置が決まった後は**置く長さ**に持ち替える
    #   str_found     最初に合った位置 (無ければ str_count + 1)
    #   str_found_end 置き換えた後ろの続き (str_found + 探す長さ)
    #   str_flag      見つかったかどうか
    def sub_string(dest, rhs, repl, type_code, heap_code)
      if_("#{rhs.tag} <> #{TT_STRING}") do
        note "探す文字列"
        vm_error(type_code)
      end
      if_("#{repl.tag} <> #{TT_STRING}") do
        note "置く文字列"
        vm_error(type_code)
      end

      note "**3 つめのオペランドは Z3 に載っています。** 組み立てで潰すので先に控える"
      line "#{str_saved_z} = #{repl.value}   ' 置く文字列のスロット"
      alloc_check(heap_code)

      string_header_into(4, dest.value)
      line "#{str_count} = #{word_at(4, MemoryLayout::ARRAY_LENGTH)}   ' 元のバイト数"
      string_header_into(4, rhs.value)
      line "#{str_target} = #{word_at(4, MemoryLayout::ARRAY_LENGTH)}   ' 探す長さ"
      find_substring(dest, rhs)

      if_else_block("#{str_found} > #{str_count}") do
        note "見つからない。前半を全部、後半は無しにして元の写しにする"
        line "#{str_flag} = 0"
        line "#{str_found} = #{str_count}"
        line "#{str_found_end} = #{str_count}"
      end
      line "#{str_flag} = 1"
      line "#{str_found_end} = #{str_found} + #{str_target}   ' 置き換えた後ろの続き"
      end_block

      note "探す長さはもう使わない。**置く長さに持ち替える** (継ぎ足しが潰さない場所)"
      string_header_into(4, str_saved_z)
      line "#{str_target} = #{word_at(4, MemoryLayout::ARRAY_LENGTH)}"
      if_("#{str_flag} = 0") { line "#{str_target} = 0   ' 見つからないので置かない" }

      note "**置き換えは 1 か所だけ**なので結果の長さは先に決まる。FOR の外で見る"
      line "Z5 = #{str_count} - #{str_found_end}   ' 後半のバイト数"
      line "Z6 = #{str_found} + #{str_target}"
      line "Z6 = Z6 + Z5"
      if_("Z6 > #{layout.max_string_bytes}") { vm_error(heap_code) }

      note "新しいスロットへ 前半 + 置く文字列 + 後半 を継ぎ足す"
      alloc_header_into(3)
      line "#{word_at(3, MemoryLayout::ARRAY_LENGTH)} = 0"
      line "#{scratch32} = 0   ' 空から始める"

      string_header_into(4, dest.value)
      line "#{scratch32_b} = #{str_found}   ' 前半"
      append_string_bytes

      string_header_into(4, str_saved_z)
      line "#{scratch32_b} = #{str_target}   ' 置く文字列"
      append_string_bytes

      string_header_into(4, dest.value)
      line "#{scratch32_b} = #{str_count} - #{str_found_end}   ' 後半"
      append_string_bytes(source_offset: str_found_end)

      alloc_commit(dest, TT_STRING)
    end

    # 元の文字列から探す文字列の最初の位置を str_found に置く
    #
    # 入力  str_count  元のバイト数
    #       str_target 探す長さ
    # 出力  str_found  最初に合った位置 (無ければ str_count + 1)
    #
    # **文字の先頭でだけ突き合わせます。** Shift_JIS は自己同期しないので、
    # 素のバイト照合だと全角の 2 バイトめに当たってしまいます (`"/"` が
    # `"ソ"` の後半に当たる類)。切れ目の判定は `length` の走査と同じです。
    #
    # **BREAK は使いません。** 見つけた後は比較で飛ばします (命令ループの
    # BREAK と見分けが付かなくなるため)。
    def find_substring(dest, rhs)
      line "#{str_found} = #{str_count} + 1   ' 見つからない印"
      if_else_block("#{str_target} = 0") do
        note "探す文字列が空。Ruby の sub と同じく先頭に挟む"
        line "#{str_found} = 0"
      end
      if_("#{str_count} >= #{str_target}") do
        line "#{str_skip} = 0"
        line "Z6 = #{str_count} - #{str_target}   ' 最後に試せる位置"
        line "FOR #{str_index} = 0 TO Z6"
        indent
        if_("#{str_found} > #{str_count}") do
          note "まだ見つかっていないときだけ見る"
          string_header_into(4, dest.value)
          string_byte_into_z7(str_index)
          char_head_flag(str_skip)
          if_("#{str_flag} = 1") do
            compare_substring_at(dest, rhs)
            if_("#{str_flag} = 1") { line "#{str_found} = #{str_index}" }
          end
        end
        dedent
        line "NEXT"
      end
      end_block
    end

    # str_index の位置から探す文字列と突き合わせ、合えば str_flag に 1 を残す
    #
    # **内側の FOR には Z5 を使います。** 上限の Z6 は外側の FOR が持って
    # いるので触れません。合わなくなった後は比較で飛ばします。
    def compare_substring_at(dest, rhs)
      line "#{str_temp} = #{str_target} - 1"
      line "FOR Z5 = 0 TO #{str_temp}"
      indent
      if_("#{str_flag} = 1") do
        note "まだ合っているあいだだけ見る"
        string_header_into(4, dest.value)
        line "#{str_limit} = #{str_index} + Z5   ' 元の位置"
        string_byte_into_z7(str_limit)
        line "#{str_limit} = Z7   ' 元のバイト"
        string_header_into(4, rhs.value)
        string_byte_into_z7("Z5")
        if_("#{str_limit} <> Z7") { line "#{str_flag} = 0" }
      end
      dedent
      line "NEXT"
    end

    # 配列をデバイスへ写す
    #
    # `$DM10 = [1, 2, 3]` は DM10・DM11・DM12 へ書きます。**刻みは幅で決まり**、
    # `.L` なら 2 ワードずつ進みます。ビットデバイスは 1 ワードが 16 ビットに
    # あたるので、`$MRL[64] = a` は 64・96・128 ビット目へ書きます。
    #
    # **個別ビット (幅なし) には書けません。** 刻みが決まらないためです。
    #
    # 要素は数値だけです。中に配列や文字列があるとエラーになります。
    # 入れ子を書き出す形は決めていません。
    def store_array_into_device(slot, error_code)
      note "**検査はすべて FOR の外に置く。** 中の BREAK は FOR を抜けるだけで"
      note "命令ループから出られず、エラーを書いてもそのまま走り続ける"
      note "個別ビットには書けない。1 要素が何ビットか決まらない"
      if_("Z8 = #{ACCESS_BIT}") { vm_error(error_code) }
      check_known_device(error_code)

      note "刻み。幅のワード数、ビットデバイスならその 16 倍"
      line "#{str_limit} = 1"
      ACCESS_WORDS.select { |_, words| words > 1 }.each_key do |access|
        if_("Z8 = #{access}") { line "#{str_limit} = #{ACCESS_WORDS.fetch(access)}" }
      end
      if_("Z5 > #{last_word_type}") { line "#{str_limit} = #{str_limit} * 16" }

      note "スロットの見出しと書き先の先頭。どちらもループの中で動かさない"
      line "Z4 = #{slot.value}"
      line "Z4 = Z4 * #{layout.array_slot_words} + #{block_offset(layout.array_pool_base)}"
      line "#{str_temp} = Z6   ' 書き先の先頭"
      line "#{scratch32_b} = #{word_at(4, MemoryLayout::ARRAY_LENGTH)}   ' 要素数"

      note "数値でない要素があった印。FOR を出てから判定する"
      line "#{str_flag} = 0"
      if_("#{scratch32_b} > 0") do
        line "Z7 = #{scratch32_b}"
        line "Z7 = Z7 - 1"
        line "FOR #{str_index} = 0 TO Z7"
        indent
        line "Z3 = #{str_index} * #{SLOT_WORDS} + Z4 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        element = slot_on(3)
        line "#{str_count} = 0"
        if_(in_range(element.tag, TT_INTEGER, TT_FLOAT)) { line "#{str_count} = 1" }
        if_else_block("#{str_count} = 0") { line "#{str_flag} = 1" }
        line "Z6 = #{str_index} * #{str_limit} + #{str_temp}"
        prepare_write_scratches(element)
        device_dispatch(:write, slot: element, error_code: error_code, checked: true)
        end_block
        dedent
        line "NEXT"
      end
      if_("#{str_flag} = 1") do
        note "数値でない要素があった。入れ子の書き出し方は決めていない"
        vm_error(error_code)
      end
    end

    # 生成コードが知っているデバイス種別かどうかを FOR に入る前に確かめる
    #
    # `device_dispatch` は知らない種別で `BREAK` を出しますが、それが `FOR` の
    # 中にあると命令ループから出られません。ここで弾いておけば通りません。
    def check_known_device(error_code)
      note "生成コードが知っている種別か。知らない種別は FOR に入る前に弾く"
      line "#{str_count} = 0"
      (word_devices + bit_devices).each do |type, _name, _writable|
        if_("Z5 = #{type}") { line "#{str_count} = 1" }
      end
      if_("#{str_count} = 0") { vm_error(error_code) }
    end

    # 定数への代入 (OP_SETCONST)
    #
    # 行き先は 2 つです。faRuby の設定 (`FARUBY_` で始まる名前) は VM 状態へ、
    # 利用者の定数は汎用グローバルのスロットへ書きます。
    #
    # **再代入も通します。** Ruby は警告しますが、ここで見分けるには「もう
    # 書いたか」を覚える場所が要り、定数 1 つにつき 1 ワード増えます。
    # 警告を出せないので、止めるか通すかのどちらかで、通す方を採りました。
    # 読みと同じ理由で `global_reg_slot` を使います (Z1 は種別)
    def set_constant(name, sym_name)
      device_table_lookup(sym_name)
      src = global_reg_slot(name)
      if_else_block("Z1 = #{SYMBOL_KIND_SETTING}") do
        if_("Z5 = #{SETTING_STR_FILL}") do
          note "固定長でデバイスへ書いたときの余りを埋めるバイト"
          line "#{state(layout.str_fill_addr)} = #{src.value}"
        end
      end
      if_("Z1 = #{SYMBOL_KIND_GLOBAL}") do
        note "利用者の定数は値スロット。型タグごと写す"
        line "Z3 = Z6"
        copy_slot(from: src, to: slot_on(3))
      end
      end_block
    end

    # --- ハッシュ ---
    #
    # 実体は配列 2 本です。値スロットの下位に鍵の配列、上位に値の配列の
    # スロット番号を入れます (デバイス参照やブロックと同じ手)。専用のプールを
    # 作らないので、確保も容量検査も配列のものがそのまま使えます。
    #
    # 引き換えにハッシュ 1 つがプールを 2 スロット消費します。

    Z_HASH_KEYS   = 4   # 鍵の配列の見出し
    Z_HASH_VALUES = 5   # 値の配列の見出し

    # R[a] = { R[a] => R[a+1], .. } (OP_HASH)
    #
    # 鍵と値が交互に並んでいるので、1 組ごとに 2 レジスタ進みます。
    # **鍵の配列と値の配列を別々に取ります。** 回収が返すスロットは連続しない
    # ので、「ARRAY_SP と ARRAY_SP + 1」を前提にはできません。読む側は値
    # スロットの +1 と +2 に番号を別々に持っているので、離れていても変わり
    # ません (doc/gc.md)。
    def new_hash(name, count_name, error_code)
      note "ハッシュは配列 2 本。**別々に取る。** 回収が返すスロットは連続しない"
      alloc_check(error_code)
      if_("#{operand(count_name)} > #{layout.max_array_len}") do
        note "1 スロットの容量を超える組の数"
        vm_error(error_code)
      end

      note "鍵の配列の見出し。**要素数は 0 にしておく。**"
      note "まだ中身を写していないので、回収に要素を見せない"
      alloc_header_into(2)
      line "#{word_at(2, MemoryLayout::ARRAY_LENGTH)} = 0"
      note "**レジスタへ書くまで守る。** 2 本目の確保が回収を起こしたとき、"
      note "1 本目はまだどのレジスタからも届かない"
      line "#{gc_pinned} = #{gc_found} + 1"
      alloc_bump

      note "値の配列の見出し。ここでも回収が走り得る"
      alloc_check(error_code)
      alloc_header_into(3)
      line "#{word_at(3, MemoryLayout::ARRAY_LENGTH)} = 0"
      alloc_bump

      note "組を写す。組の数 0 (空ハッシュ) では引き算もしない"
      if_("#{operand(count_name)} > 0") do
        line "Z4 = #{operand(count_name)} - 1"
        line "FOR Z5 = 0 TO Z4"
        indent
        line "Z6 = (#{operand(name)} + Z5 * 2) * #{SLOT_WORDS} + #{reg_offset}   ' 鍵"
        line "Z7 = Z5 * #{SLOT_WORDS} + Z2 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        copy_slot(from: slot_on(6), to: slot_on(7))
        line "Z6 = (#{operand(name)} + Z5 * 2 + 1) * #{SLOT_WORDS} + #{reg_offset}   ' 値"
        line "Z7 = Z5 * #{SLOT_WORDS} + Z3 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        copy_slot(from: slot_on(6), to: slot_on(7))
        dedent
        line "NEXT"
      end

      note "写し終えたので要素数を入れる"
      line "#{word_at(2, MemoryLayout::ARRAY_LENGTH)} = #{operand(count_name)}"
      line "#{word_at(3, MemoryLayout::ARRAY_LENGTH)} = #{operand(count_name)}"

      dest = reg_slot(name)
      note "鍵の配列の番号は守っていたところから戻す (スロット + 1)"
      line "#{dest.word(0)} = #{gc_pinned} - 1   ' 鍵の配列"
      line "#{dest.word(1)} = #{gc_found}   ' 値の配列"
      line "#{dest.tag} = #{TT_HASH}"
      note "レジスタから届くようになったので守りを解く"
      line "#{gc_pinned} = 0"
    end

    # Z に載っている値スロットどうしを写す
    # **スロットを渡します。**呼ぶ側が Z 番号を知らずに済むように。
    # Z はアドレスの作り方であって、写す側の関心ではありません
    def copy_slot(from:, to:)
      line "#{to.value} = #{from.value}"
      line "#{to.tag} = #{from.tag}"
    end

    # 鍵の配列の見出しを Z4 に、組の数を32ビットスクラッチ B に置く
    #
    # 値の配列が要らないときはこちらを使います。**Z5 を書かない**ので、
    # メソッド番号を持ったままでも呼べます。
    def hash_keys_into_z(ref)
      note "鍵の配列の見出し。R[a] を書き換える前に読む"
      line "Z#{Z_HASH_KEYS} = #{ref.word(0)}"
      line "Z#{Z_HASH_KEYS} = Z#{Z_HASH_KEYS} * #{layout.array_slot_words} + " \
           "#{block_offset(layout.array_pool_base)}"
      line "#{scratch32_b} = #{word_at(Z_HASH_KEYS, MemoryLayout::ARRAY_LENGTH)}" \
           "   ' 組の数"
    end

    # 鍵と値の配列の見出しを Z に置き、組の数を32ビットスクラッチ B に置く
    def hash_slots_into_z(ref)
      hash_keys_into_z(ref)
      line "Z#{Z_HASH_VALUES} = #{ref.word(1)}   ' 値の配列"
      line "Z#{Z_HASH_VALUES} = Z#{Z_HASH_VALUES} * #{layout.array_slot_words} + " \
           "#{block_offset(layout.array_pool_base)}"
    end

    # 鍵を先頭から探し、見つかった位置を32ビットスクラッチに置く (無ければ -1)
    #
    # ハッシュ表は作らず順に見ます。容量が #{'%d'} 程度なら、ハッシュ値を
    # 計算するより速いためです。
    #
    # **一致は型と値の両方**です。Ruby の Hash も `eql?` で引くので
    # `{1 => :a}[1.0]` は `nil` です。ここは合っています。
    def find_hash_key(key)
      note "鍵を先頭から探す。一致は型と値の両方 (Ruby の eql? と同じ)"
      line "#{scratch32} = -1"
      if_("#{scratch32_b} > 0") do
        line "Z8 = #{scratch32_b}"
        line "Z8 = Z8 - 1"
        line "FOR Z6 = 0 TO Z8"
        indent
        if_("#{scratch32} < 0") do
          note "最初に一致したものを採る"
          line "Z7 = Z6 * #{SLOT_WORDS} + Z#{Z_HASH_KEYS} + #{MemoryLayout::ARRAY_HEADER_WORDS}"
          element = slot_on(7)
          if_("#{element.tag} = #{key.tag}") do
            if_else_block("#{key.tag} = #{TT_STRING}") do
              note "文字列の鍵は中身で照合する。スロットが違っても同じ鍵"
              compare_string_content(element.value, key.value)
              if_("#{str_flag} = 1") { line "#{scratch32} = Z6" }
            end
            if_("#{element.value} = #{key.value}") { line "#{scratch32} = Z6" }
            end_block
          end
        end
        dedent
        line "NEXT"
      end
    end

    # 見つかった位置の値スロットを Z7 に置く
    def hash_value_into_z
      line "Z7 = #{scratch32}"
      line "Z7 = Z7 * #{SLOT_WORDS} + Z#{Z_HASH_VALUES} + #{MemoryLayout::ARRAY_HEADER_WORDS}"
      slot_on(7)
    end

    # R[a] = R[a][R[a+1]] (ハッシュ)。無い鍵は Ruby と同じく nil
    def load_hash_index(ref, key)
      hash_slots_into_z(ref)
      find_hash_key(key)
      if_else_block("#{scratch32} < 0") do
        note "無い鍵は nil (Ruby と同じ)"
        set_slot_nil(ref)
      end
      element = hash_value_into_z
      line "#{ref.value} = #{element.value}"
      line "#{ref.tag} = #{element.tag}"
      end_block
    end

    # R[a][R[a+1]] = R[a+2] (ハッシュ)
    def store_hash_index(ref, key, value, heap_code)
      hash_slots_into_z(ref)
      find_hash_key(key)
      if_else_block("#{scratch32} >= 0") do
        note "既にある鍵は値だけ差し替える"
        element = hash_value_into_z
        line "#{element.value} = #{value.value}"
        line "#{element.tag} = #{value.tag}"
      end
      note "新しい鍵は鍵と値の両方の末尾に足す"
      if_("#{scratch32_b} >= #{layout.max_array_len}") do
        note "1 スロットの容量がいっぱい"
        vm_error(heap_code)
      end
      line "#{scratch32} = #{scratch32_b}"
      line "Z7 = #{scratch32}"
      line "Z7 = Z7 * #{SLOT_WORDS} + Z#{Z_HASH_KEYS} + #{MemoryLayout::ARRAY_HEADER_WORDS}"
      new_key = slot_on(7)
      line "#{new_key.value} = #{key.value}"
      line "#{new_key.tag} = #{key.tag}"
      element = hash_value_into_z
      line "#{element.value} = #{value.value}"
      line "#{element.tag} = #{value.tag}"
      line "Z8 = #{scratch32_b}"
      line "Z8 = Z8 + 1   ' 組の数を 1 増やす"
      line "#{word_at(Z_HASH_KEYS, MemoryLayout::ARRAY_LENGTH)} = Z8"
      line "#{word_at(Z_HASH_VALUES, MemoryLayout::ARRAY_LENGTH)} = Z8"
      end_block
    end

    # --- ブロックと上位の変数 ---

    # R[a] = 子 irep b から作ったブロック (OP_BLOCK)
    #
    # メソッドと違い、ブロックは外側のローカル変数を読み書きします。そのため
    # 本体の irep だけでなく **定義元のフレーム**も覚えておきます。
    # 値スロットは 2 ワードあるので下位に irep、上位にフレーム番号を入れます。
    def load_block(name, child_name, error_code)
      child_irep_into(scratch_lo, child_name, error_code)
      dest = reg_slot(name)
      line "#{dest.word(0)} = #{scratch_lo}   ' 本体の irep"
      line "#{dest.word(1)} = #{current_frame_expr}   ' 定義元のフレーム"
      line "#{dest.tag} = #{TT_PROC}"
    end

    # 実行中のフレーム番号。トップレベルなら FRAME_NONE
    def current_frame_expr
      line "Z4 = #{MemoryLayout::FRAME_NONE}"
      if_("#{state(layout.frame_sp_addr)} > 0") do
        line "Z4 = #{state(layout.frame_sp_addr)} - 1"
      end
      "Z4"
    end

    # 上位の変数の入っているレジスタ窓を Z6 に求める (OP_GETUPVAR / OP_SETUPVAR)
    #
    # オペランド c は遡る段数です。フレームの「定義元」を c 回辿ります。
    # 辿り切る前に鎖が尽きたらエラーですが、**FOR の中で BREAK すると FOR を
    # 抜けるだけ**なので、印を立てておいて外で判定します。
    def upvar_base(level_name, error_code)
      if_("#{state(layout.frame_sp_addr)} = 0") do
        note "トップレベルには外側が無い"
        vm_error(error_code)
      end
      note "定義元のフレームを #{level_name} 段たどる"
      line "Z3 = #{top_frame_expr}"
      line "Z4 = #{word_at(3, MemoryLayout::FRAME_OUTER)}"
      line "#{scratch_lo} = 0   ' 鎖が尽きた印"
      if_("#{operand(level_name)} > 0") do
        line "FOR Z5 = 1 TO #{operand(level_name)}"
        indent
        if_else_block("Z4 = #{MemoryLayout::FRAME_NONE}") { line "#{scratch_lo} = 1" }
        line "Z3 = #{frame_expr('Z4')}"
        line "Z4 = #{word_at(3, MemoryLayout::FRAME_OUTER)}"
        end_block
        dedent
        line "NEXT"
      end
      if_("#{scratch_lo} <> 0") do
        note "指定された段数だけ遡れなかった"
        vm_error(error_code)
      end

      note "たどり着いたフレームのレジスタ窓。FRAME_NONE ならトップレベル"
      line "Z6 = #{layout.offset_of(layout.reg_file_base)}"
      if_("Z4 <> #{MemoryLayout::FRAME_NONE}") do
        line "Z3 = #{frame_expr('Z4')}"
        line "Z6 = #{word_at(3, MemoryLayout::FRAME_OWN_BASE)}"
      end
    end

    # R[a] = 外側の R[b] (OP_GETUPVAR)
    def load_upvar(name, index_name, level_name, error_code)
      upvar_base(level_name, error_code)
      src = devices.frame_slot([:upvar, name], operand(index_name),
                     "Z6", z: Z_VALUE)
      dest = reg_slot(name)
      line "#{dest.value} = #{src.value}"
      line "#{dest.tag} = #{src.tag}"
    end

    # 外側の R[b] = R[a] (OP_SETUPVAR)
    def store_upvar(name, index_name, level_name, error_code)
      src = reg_slot(name)
      upvar_base(level_name, error_code)
      dest = devices.frame_slot([:upvar, name], operand(index_name),
                      "Z6", z: Z_VALUE)
      line "#{dest.value} = #{src.value}"
      line "#{dest.tag} = #{src.tag}"
    end

    # 実行中の irep を切り替える。レジスタ窓が領域に収まるかも見る
    def switch_to_irep(index_expr, depth_code)
      line "#{state(layout.cur_irep_addr)} = #{index_expr}"
      load_irep_state("#{index_expr} * #{MemoryLayout::IREP_TABLE_STRIDE} + " \
                      "#{irep_table_offset}")
      note "レジスタ窓が領域からはみ出さないこと"
      line "#{scratch_lo} = #{state(layout.reg_base_addr)} + " \
           "#{state(layout.nregs_addr)} * #{SLOT_WORDS}"
      if_("#{scratch_lo} > #{layout.offset_of(layout.reg_slot_addr(layout.max_regs))}") do
        vm_error(depth_code)
      end
    end

    # メソッド本体の入口 (OP_ENTER)
    #
    # aspec は 24 ビットで、16 ビットの #{layout.device_name} には収まりません。
    # そのため上位バイトを operand a、下位 2 バイトを operand b に分けて持ちます
    # (fetch_u24 を参照)。必須引数の数は `aspec >> 18` で、これは上位バイトを
    # 4 で割った値と同じです。残りのビットが立っていれば省略可能引数・可変長・
    # キーワードのいずれかで、いずれも未対応です。
    def enter_method(name, error_code)
      note "必須引数の数 = aspec >> #{ASPEC_REQ_SHIFT}。上位バイトを 4 で割った値と同じ"
      line "Z3 = #{operand(name)} / 4"
      if_("#{operand(name)} <> Z3 * 4") do
        note "必須引数以外の指定 (省略可能・可変長・キーワード) は未対応"
        vm_error(error_code)
      end
      if_("#{operand(:b)} <> 0") { vm_error(error_code) }

      note "ブロックは引数の数を検査しない。Ruby は足りなければ nil、余れば捨てる"
      note "(引数を書かないブロックでも times は 1 個渡す)"
      line "Z4 = 0"
      if_("#{state(layout.frame_sp_addr)} > 0") do
        line "Z5 = #{top_frame_expr}"
        if_("#{word_at(5, MemoryLayout::FRAME_KIND)} >= " \
            "#{MemoryLayout::FRAME_KIND_ITERATE}") do
          line "Z4 = 1"
        end
      end
      if_("Z4 = 0") do
        if_("#{state(layout.call_argc_addr)} <> Z3") do
          note "実引数の数が定義と違う"
          vm_error(error_code)
        end
      end

      note "引数の後ろのレジスタを空にする (未代入のローカル変数は偽になる)"
      note "受け取れなかった引数も空になる (Ruby の nil に相当)"
      if_("#{state(layout.call_argc_addr)} < Z3") do
        line "Z3 = #{state(layout.call_argc_addr)}"
      end
      line "Z4 = (Z3 + 1) * #{SLOT_WORDS} + #{reg_offset}"
      line "Z5 = #{state(layout.nregs_addr)} * #{SLOT_WORDS} + #{reg_offset} - 1"
      if_("Z4 <= Z5") do
        line "FOR Z6 = Z4 TO Z5"
        indent
        line "#{word_at(6)} = 0"
        dedent
        line "NEXT"
      end
    end

    # 呼び出し元へ戻る (OP_RETURN)
    #
    # 反復のフレームなら「戻る」のではなく **次の回に入り直します**。
    # VM は再帰できないため、繰り返しはここで組み立てます。
    def return_from_method(name)
      if_else_block("#{state(layout.frame_sp_addr)} = 0") do
        note "トップレベルの return は VM 停止"
        vm_finish
      end
      line "Z3 = #{top_frame_expr}"
      note "**new は戻り値を写さない。** R[0] に残っているのは確保した"
      note "オブジェクトで、それがそのまま Counter.new の値になる"
      if_else_block("#{word_at(3, MemoryLayout::FRAME_KIND)} = " \
                    "#{MemoryLayout::FRAME_KIND_NEW}") do
        pop_frame
      end
      if_else_block("#{word_at(3, MemoryLayout::FRAME_KIND)} >= " \
                    "#{MemoryLayout::FRAME_KIND_ITERATE}") do
        advance_iteration(name)
      end
      note "R[a] を R[0] へ写す。R[0] は呼んだ側の R[a] と同じ場所なので"
      note "これで戻り値が呼び出し元から見える位置に入る"
      src = reg_slot(name)
      dest = devices.reg_slot([:reg_self, name], "0", z: Z_SECONDARY)
      line "#{dest.value} = #{src.value}"
      line "#{dest.tag} = #{src.tag}"
      pop_frame
      end_block
      end_block
      end_block
    end

    # 反復のフレーム。次の回があれば入り直し、無ければ抜ける
    #
    # **any? / all? / none? はここでブロックの値を見ます。** ほかの反復は
    # ブロックの値を捨てますが、述語は毎回それが答えになりうるためです。
    def advance_iteration(name)
      array_fill_element(name)
      predicate_decision(name)
      line "#{scratch32} = #{long_at(3, MemoryLayout::FRAME_INDEX)} + 1"
      if_("#{frame_kind} = #{MemoryLayout::FRAME_KIND_LOOP}") do
        note "loop は上限が無い。**break でしか終わらない。**"
        note "上限に合わせて必ず次の回へ入れる (添字は数えないので 0 のまま)"
        line "#{scratch32} = #{long_at(3, MemoryLayout::FRAME_LIMIT, secondary: true)}"
      end
      if predicates?
        if_("#{state(layout.pred_stop_addr)} <> 0") do
          note "述語が答えを出した。残りは見ずに終わらせる"
          line "#{scratch32} = #{long_at(3, MemoryLayout::FRAME_LIMIT, secondary: true)} + 1"
        end
      end
      if_else_block("#{scratch32} <= #{long_at(3, MemoryLayout::FRAME_LIMIT, secondary: true)}") do
        note "次の回。PC を 0 に戻し、ブロックの引数を更新するだけ"
        note "irep もレジスタ窓もそのまま使い回す"
        write_long_at(3, MemoryLayout::FRAME_INDEX, scratch_source)
        set_block_argument
        line "#{pc} = 0"
      end
      note "反復の終わり。R[0] にはレシーバが残っており、それが呼び出しの値になる"
      note "**述語だけは R[0] を答えに書き換えます。** 打ち切ったときは"
      note "predicate_decision が書いてあるので、尽きたときだけここで書く"
      if predicates?
        if_("#{state(layout.pred_stop_addr)} = 0") { predicate_exhausted }
      end
      pop_frame
      end_block
    end

    # ブロックの値をその回の要素へ書く (Array.new(n) { |i| })
    #
    # **添字は増やす前のものです。** いま終わった回の位置に書きます。
    # 配列は R[0] (= 呼んだ側の R[a]) にあり、反復の間ずっとそこにいます。
    def array_fill_element(name)
      if_("#{frame_kind} = #{MemoryLayout::FRAME_KIND_ARRAY_FILL}") do
        value = devices.reg_slot([:fill_value, name], operand(name), z: Z_PRIMARY)
        line "Z4 = 0 + #{reg_offset}   ' 窓をずらした後の R[0] が配列"
        line "Z2 = #{long_at(4, SLOT_VALUE_OFFSET, secondary: true)} * " \
             "#{layout.array_slot_words} + #{block_offset(layout.array_pool_base)}"
        line "Z2 = #{long_at(3, MemoryLayout::FRAME_INDEX)} * #{SLOT_WORDS} + Z2 + " \
             "#{MemoryLayout::ARRAY_HEADER_WORDS}"
        copy_slot(from: value, to: slot_on(2))
      end
    end

    # ブロックの値を見て、打ち切るかどうかを決める (any? / all? / none?)
    #
    # **旗は 1 つの命令の中でしか生きません。** ここで書いて
    # advance_iteration がその場で読みます。
    #
    # 打ち切るときに R[0] (レシーバの位置) を答えで潰します。**もう要素を
    # 取り出さないので潰してよい**のが、ここで場所を増やさずに済む理由です。
    def predicate_decision(name)
      return unless predicates?

      line "#{state(layout.pred_stop_addr)} = 0"
      if_("#{frame_kind} >= #{MemoryLayout::FRAME_KIND_ANY}") do
        note "**鍵と Z の両方を分けます。** 鍵が同じだと「別の枝でアドレスを"
        note "載せた」で生成器が止まり (ふつうの return も同じ場所を使う)、"
        note "**Z が同じだと黙って後の方だけが残ります。** 既定は [:reg, :a]"
        note "以外すべて Z2 なので、ここは Z1 を名指しします。Z1 はこの時点で"
        note "命令の取り出しを終えていて空いています (Z3 はフレーム)"
        value = devices.reg_slot([:pred_value, name], operand(name), z: Z_PRIMARY)
        result = devices.reg_slot([:pred_result, name], "0", z: Z_SECONDARY)
        MemoryLayout::PREDICATE_RULES.each do |kind, (stop_on_true, stopped)|
          if_("#{frame_kind} = #{kind}") do
            note "#{MemoryLayout::FRAME_KIND_NAMES.fetch(kind)}: " \
                 "ブロックの値が#{stop_on_true ? '真' : '偽'}なら打ち切って " \
                 "#{stopped} を返す"
            comparison = stop_on_true ? "> #{TT_FALSE}" : "<= #{TT_FALSE}"
            if_("#{value.tag} #{comparison}") do
              assign_bool(result, stopped)
              line "#{state(layout.pred_stop_addr)} = 1"
            end
          end
        end
      end
    end

    # 最後まで打ち切られなかったときの答え。**止まったときの逆**
    def predicate_exhausted
      return unless predicates?

      if_("#{frame_kind} >= #{MemoryLayout::FRAME_KIND_ANY}") do
        result = devices.reg_slot([:pred_done], "0", z: Z_SECONDARY)
        MemoryLayout::PREDICATE_RULES.each do |kind, (_stop_on_true, stopped)|
          if_("#{frame_kind} = #{kind}") do
            note "#{MemoryLayout::FRAME_KIND_NAMES.fetch(kind)}: " \
                 "尽きたら #{!stopped}"
            assign_bool(result, !stopped)
          end
        end
      end
    end

    # 添字をブロックの引数へ (times / upto / Array.new)
    def pass_index_to_block(argument)
      line "#{argument.value} = #{scratch32}"
      line "#{argument.tag} = #{TT_INTEGER}"
      line "#{state(layout.call_argc_addr)} = 1"
    end

    # ブロックに渡す値と引数の数を書く
    #
    # 何を渡すかはフレームの種別で決まります。times / upto は添字、a.each は
    # その位置の要素、h.each は鍵と値です。レシーバは R[0] に残っています。
    # Z3 は呼ぶ側がフレームを指したままにしています。
    #
    # **Z6 は使えません。** enter_iteration が移り先の irep を載せています。
    #
    # **引数の数もここで書きます。** 反復の途中でユーザー定義メソッドを呼ぶと
    # call_argc がその引数の数で上書きされ、次の回の OP_ENTER が引数の後ろだと
    # 思った位置からレジスタを消してブロックの引数を壊すためです。
    # 再突入 (OP_RETURN) からも呼ばれるので、ここで書けば毎回正しくなります。
    def set_block_argument
      line "Z2 = #{SLOT_WORDS} + #{reg_offset}"
      argument = slot_on(2)
      element = slot_on(Z_ARRAY_ELEMENT)
      chain_head(true, "#{frame_kind} = #{MemoryLayout::FRAME_KIND_LOOP}")
      indent
      note "loop はブロックに何も渡さない。**引数の数だけ書く。**"
      note "Ruby の loop { |i| } も i は nil で、ここでは未代入のまま"
      line "#{state(layout.call_argc_addr)} = 0"
      dedent
      chain_head(false, "#{frame_kind} = #{MemoryLayout::FRAME_KIND_ITERATE}")
      indent
      note "times / upto は添字を渡す"
      pass_index_to_block(argument)
      dedent
      chain_head(false, "#{frame_kind} = #{MemoryLayout::FRAME_KIND_ARRAY_FILL}")
      indent
      note "**Array.new も添字です。** R[0] が配列なので、下のコレクションの"
      note "枝に落ちると要素を渡してしまいます。種別で見分けます"
      note "**旗を立てて 1 つの枝にまとめられません。** Z6 には移り先の irep が"
      note "載っていて、空いている Z が無いためです (3 行なので分けた方が安い)"
      pass_index_to_block(argument)
      dedent
      line "ELSE"
      indent
      note "**残りはコレクションの反復です** (each / any? / all? / none?)。"
      note "渡す値は種別ではなく **R[0] (レシーバ) の型タグ**で決まります。"
      note "述語は配列とハッシュで種別を分けていないためです"
      line "Z4 = 0 + #{reg_offset}   ' 窓をずらした後の R[0] がレシーバ"
      chain_head(true, "#{slot_on(4).tag} = #{TT_HASH}")
      indent
      note "ハッシュは鍵と値を渡す"
      receiver = slot_on(4)
      pool_element_into_z(receiver.word(0))
      line "#{argument.value} = #{element.value}"
      line "#{argument.tag} = #{element.tag}"
      line "Z2 = 2 * #{SLOT_WORDS} + #{reg_offset}   ' R[2] に値"
      pool_element_into_z(receiver.word(1))
      line "#{argument.value} = #{element.value}"
      line "#{argument.tag} = #{element.tag}"
      line "#{state(layout.call_argc_addr)} = 2"
      dedent
      line "ELSE"
      indent
      note "配列はその位置の要素を渡す"
      note "**スロット番号は 2 つ目のスクラッチへ。** 1 つ目には反復の添字が"
      note "載っていて、これから要素の位置を出すのに使う"
      pool_element_into_z(long_at(4, SLOT_VALUE_OFFSET, secondary: true))
      line "#{argument.value} = #{element.value}"
      line "#{argument.tag} = #{element.tag}"
      line "#{state(layout.call_argc_addr)} = 1"
      dedent
      line "END IF"
      dedent
      line "END IF"
    end

    # R[0] をトップレベルの self (main) にする
    #
    # **mruby は `OP_LOADSELF` を書きません。** R[0] が self である前提で
    # 呼び出すので、潰したままにするとタグが `TT_EMPTY` になり、レシーバが
    # self の組み込みメソッド (`loop`) が型検査で弾かれます。自分自身への
    # 呼び出しで渡されていくため、ここを self にすればメソッドの中でも
    # self のままになります。
    def set_top_level_self
      note "R[0] はトップレベルの self (main)。**mruby は OP_LOADSELF を書かない**"
      line "Z1 = #{reg_offset}"
      slot = slot_on(1)
      line "#{slot.value} = #{TT_CANONICAL_VALUE.fetch(TT_OBJECT)}"
      line "#{slot.tag} = #{TT_OBJECT}"
    end

    # 実行中のフレームの種別 (Z3 がそのフレームを指していること)
    def frame_kind = "#{word_at(3, MemoryLayout::FRAME_KIND)}"

    # スロット番号の式から、今の反復位置にある要素の先頭を Z5 に置く
    def pool_element_into_z(slot_number)
      line "Z7 = #{slot_number}   ' スロット番号"
      line "Z7 = Z7 * #{layout.array_slot_words} + #{block_offset(layout.array_pool_base)}"
      line "Z#{Z_ARRAY_ELEMENT} = #{scratch32}"
      line "Z#{Z_ARRAY_ELEMENT} = Z#{Z_ARRAY_ELEMENT} * #{SLOT_WORDS} + Z7 + " \
           "#{MemoryLayout::ARRAY_HEADER_WORDS}"
    end

    # 積んであるフレームから PC・irep・レジスタ窓を復元する
    def pop_frame
      line "#{state(layout.frame_sp_addr)} = #{state(layout.frame_sp_addr)} - 1"
      note "外した段がそのまま戻り先。減らした後なので top_frame_expr ではない"
      line "Z3 = #{frame_expr(state(layout.frame_sp_addr))}"
      line "#{pc} = #{word_at(3, MemoryLayout::FRAME_RETURN_PC)}"
      line "Z5 = #{word_at(3, MemoryLayout::FRAME_RETURN_IREP)}"
      line "#{state(layout.reg_base_addr)} = " \
           "#{word_at(3, MemoryLayout::FRAME_RETURN_BASE)}"
      line "#{state(layout.cur_irep_addr)} = Z5"
      load_irep_state("Z5 * #{MemoryLayout::IREP_TABLE_STRIDE} + #{irep_table_offset}")
    end

    # index 段目のフレームを指す式
    def frame_expr(index)
      "#{index} * #{MemoryLayout::FRAME_WORDS} + " \
        "#{layout.offset_of(layout.frame_stack_base)} + Z#{Z_INSTANCE}"
    end

    # 積んである一番上のフレーム = 実行中のフレームを指す式 (frame_sp - 1 段目)
    def top_frame_expr = frame_expr("(#{state(layout.frame_sp_addr)} - 1)")

    # --- 反復 ---

    # R[a].メソッド(R[a+1]..) { ブロック } (OP_SENDB)
    #
    # `3.times do |i| ... end` は OP_SENDB ですが、繰り返すのは `Integer#times`
    # の側です。VM は再帰できないため、反復フレームに「今何回目か」と「上限」を
    # 持たせ、ブロックの OP_RETURN で次の回に入り直します。
    def send_block_method(name, sym_name, argc_name, unknown_code, type_code,
                          block_code, depth_code, heap_code)
      method_table_lookup(sym_name)
      if_("Z4 <> #{SYMBOL_KIND_METHOD}") { vm_error(unknown_code) }
      note "ブロックを取るメソッドはレシーバの型で並んでいるため連続していない"
      line "Z6 = 0"
      block_methods.each { |code| if_("Z5 = #{code}") { line "Z6 = 1" } }
      if_("Z6 = 0") do
        note "ブロックを取らないメソッドにブロックを渡した"
        vm_error(unknown_code)
      end
      note "**new だけ引数の数を突き合わせません** (ブロック無しと同じ理由)"
      if_("Z5 <> #{METHOD_NEW}") do
        if_("#{operand(argc_name)} <> Z8") { vm_error(unknown_code) }
      end

      recv = reg_slot(name)
      check_receiver_type(recv, type_code)

      note "ブロックは引数の後ろ R[a + 引数の数 + 1] にある"
      block = devices.reg_slot([:block, name],
                                   "#{operand(name)} + #{operand(argc_name)} + 1", z: Z_VALUE)
      if_("#{block.tag} <> #{TT_PROC}") { vm_error(block_code) }

      iteration_range(name, recv, type_code, heap_code)
      if_else_block("#{scratch32} <= #{scratch32_b}") do
        enter_iteration(name, argc_name, depth_code)
      end
      note "1 回も回らないとき。each / times / upto はレシーバがそのまま値になる"
      note "**述語だけは答えを書きます。** 空の any? は false、all? と none? は"
      note "true で、1 回も回らないのでフレームを積まずにここで決まります"
      each_predicate_kind do |code, kind|
        stopped = MemoryLayout::PREDICATE_RULES.fetch(kind)[1]
        if_("Z5 = #{code}") do
          note "#{MemoryLayout::FRAME_KIND_NAMES.fetch(kind)}: 空なら #{!stopped}"
          assign_bool(recv, !stopped)
        end
      end
      end_block
    end

    # 反復の範囲を scratch32 (現在値) と scratch32_b (上限) に置く
    def iteration_range(name, recv, type_code, heap_code)
      line "IF Z5 = #{METHOD_LOOP} THEN"
      indent
      note "loop は上限が無い。どちらも 0 にしておき、比較は種別で飛ばす"
      line "#{scratch32} = 0"
      line "#{scratch32_b} = 0"
      dedent
      line "ELSE IF Z5 = #{METHOD_TIMES} THEN"
      indent
      note "n.times は 0 から n-1 まで"
      line "#{scratch32} = 0"
      line "#{scratch32_b} = #{recv.value} - 1"
      dedent
      line "ELSE IF Z5 = #{METHOD_NEW} THEN"
      indent
      array_fill_range(name, recv, type_code, heap_code)
      dedent
      line "ELSE IF Z5 = #{METHOD_UPTO} THEN"
      indent
      note "a.upto(b) は a から b まで"
      limit = reg_next_slot(name)
      if_("#{limit.tag} <> #{TT_INTEGER}") { vm_error(type_code) }
      line "#{scratch32} = #{recv.value}"
      line "#{scratch32_b} = #{limit.value}"
      dedent
      line "ELSE"
      indent
      note "**残りはコレクションの反復です** (each / any? / all? / none?)。"
      note "0 から要素数-1 まで回り、数え方はどれも同じ"
      note "ハッシュは組の数。どちらも Z5 (メソッド番号) を壊さない方で読む"
      if_else_block("#{recv.tag} = #{TT_HASH}") { hash_keys_into_z(recv) }
      array_slot_into_z(recv)
      end_block
      line "#{scratch32} = 0"
      line "#{scratch32_b} = #{scratch32_b} - 1"
      end_block
    end

    # Array.new(n) { |i| } の準備。**先に配列を確保して R[a] に置きます**
    #
    # R[0] (= 呼んだ側の R[a]) が反復の間ずっと配列を指すので、書き込む先を
    # 毎回そこから引けます。尽きればそれがそのまま呼び出しの値になります。
    #
    # **Array 以外は型のエラーにします。** `Counter.new { }` もここで落ちます
    # (利用者のクラスにブロックを渡す形は未対応)。
    def array_fill_range(name, recv, type_code, heap_code)
      if_("#{recv.tag} <> #{TT_BUILTIN_CLASS}") { vm_error(type_code) }
      if_("#{recv.word(0)} <> #{BUILTIN_CLASS_ARRAY}") { vm_error(type_code) }
      note "**鍵は upto と分けます。** 同じ鍵だと「別の枝でアドレスを載せた」"
      note "で生成器が止まります (どちらも R[a+1] を見る別の枝)"
      size = devices.reg_slot([:new_size, name], "#{operand(name)} + 1",
                              z: Z_SECONDARY)
      if_("#{size.tag} <> #{TT_INTEGER}") { vm_error(type_code) }
      if_("#{size.value} < 0") { vm_error(type_code) }
      if_("#{size.value} > #{layout.max_array_len}") do
        note "1 スロットに収まらない大きさ"
        vm_error(heap_code)
      end
      note "**要素数は Z8 に置きます。** Z5 はメソッド番号で、"
      note "この後の enter_iteration が種別を決めるのに読みます"
      line "Z8 = #{size.value}   ' 要素数"
      alloc_check(heap_code)
      alloc_header_into(4)
      line "#{word_at(4, MemoryLayout::ARRAY_LENGTH)} = Z8"
      note "**先に nil で埋めます。** ブロックが途中で break しても、"
      note "書いていない要素を値スロットとして読まれないようにするため"
      if_("Z8 > 0") do
        line "Z6 = Z8 - 1"
        line "FOR Z7 = 0 TO Z6"
        indent
        line "Z1 = Z7 * #{SLOT_WORDS} + Z4 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        element = slot_on(1)
        line "#{element.value} = 0"
        line "#{element.tag} = #{TT_NIL}"
        dedent
        line "NEXT"
      end
      note "**R[a] を配列で潰します。** これが呼び出しの値になり、"
      note "反復の間は R[0] として書き込む先を引くのにも使います"
      dest = devices.reg_slot([:new_dest, name], operand(name), z: Z_VALUE)
      alloc_commit(dest, TT_ARRAY)
      note "0 から 要素数-1 まで。0 個なら 1 回も回らない"
      line "#{scratch32} = 0"
      line "#{scratch32_b} = Z8 - 1"
    end

    # 反復フレームを積み、ブロックの本体へ移る
    def enter_iteration(name, argc_name, depth_code, identity: false)
      push_frame(depth_code, "#{operand(name)} * #{SLOT_WORDS}",
                 outer: MemoryLayout::FRAME_NONE,
                 kind: MemoryLayout::FRAME_KIND_ITERATE)
      # **恒等ブロックの道では述語しか来ません。** Z5 は 29-31 のどれかなので、
      # each / loop / new の判定は 1 度も真になりません (18 行ぶん)
      unless identity
        if_("Z5 = #{METHOD_EACH}") do
          note "each はブロックに添字ではなく要素を渡す"
          note "ハッシュは鍵と値の 2 つを渡すので種別を分ける"
          line "Z4 = 0 + #{reg_offset}   ' 窓をずらした後の R[0] がレシーバ"
          if_else_block("#{slot_on(4).tag} = #{TT_HASH}") do
            line "#{frame_kind} = #{MemoryLayout::FRAME_KIND_HASH_EACH}"
          end
          line "#{frame_kind} = #{MemoryLayout::FRAME_KIND_EACH}"
          end_block
        end
        if_("Z5 = #{METHOD_LOOP}") do
          note "loop は上限が無く、ブロックに渡す値も無い"
          line "#{frame_kind} = #{MemoryLayout::FRAME_KIND_LOOP}"
        end
      end
      note "**述語は渡す値を種別で分けません。** R[0] の型タグで決まるので、"
      note "種別が持つのは「ブロックの値をどう使うか」だけです"
      each_predicate_kind do |code, kind|
        if_("Z5 = #{code}") { line "#{frame_kind} = #{kind}" }
      end
      unless identity
        if_("Z5 = #{METHOD_NEW}") do
          note "Array.new はブロックの値を要素へ書く。渡すのは添字"
          line "#{frame_kind} = #{MemoryLayout::FRAME_KIND_ARRAY_FILL}"
        end
      end
      if identity
        note "**恒等ブロックは最後の irep です。** 中身は `OP_RETURN R[1]` の"
        note "2 バイトだけで、ホストがブロック無しの述語を見つけたときだけ"
        note "足します (irep を 1 枠使うので、使わないプログラムでは出ません)"
        line "Z6 = #{state(layout.num_ireps_addr)} - 1   ' 本体の irep"
        line "Z7 = #{MemoryLayout::FRAME_NONE}   ' 定義元は無い"
      else
        note "窓をずらした後、ブロックは R[引数の数 + 1] にある"
        line "Z2 = (#{operand(argc_name)} + 1) * #{SLOT_WORDS} + #{reg_offset}"
        line "Z6 = #{word_at(2, SLOT_VALUE_OFFSET)}       ' 本体の irep"
        line "Z7 = #{word_at(2, SLOT_VALUE_OFFSET + 1)}   ' 定義元のフレーム"
      end
      note "反復の状態と定義元をフレームに書く (Z3 は push_frame が指したまま)"
      line "#{word_at(3, MemoryLayout::FRAME_OUTER)} = Z7"
      write_long_at(3, MemoryLayout::FRAME_INDEX, scratch_source)
      write_long_at(3, MemoryLayout::FRAME_LIMIT, scratch_source(layout.temp32_b_addr))
      note "渡す値と引数の数はどちらもフレームの種別で決まる。まとめて書く"
      set_block_argument
      switch_to_irep("Z6", depth_code)
      line "#{pc} = 0"
    end

    # 反復を打ち切って R[a] を返す (OP_BREAK)
    def break_from_block(name, block_code)
      if_("#{state(layout.frame_sp_addr)} = 0") do
        note "反復の外での break"
        vm_error(block_code)
      end
      line "Z3 = #{top_frame_expr}"
      if_("#{word_at(3, MemoryLayout::FRAME_KIND)} < " \
          "#{MemoryLayout::FRAME_KIND_ITERATE}") do
        vm_error(block_code)
      end
      note "break の値を R[0] へ。R[0] は呼んだ側の R[a] と同じ場所"
      src = reg_slot(name)
      dest = devices.reg_slot([:reg_self, name], "0", z: Z_SECONDARY)
      line "#{dest.value} = #{src.value}"
      line "#{dest.tag} = #{src.tag}"
      pop_frame
    end

    # --- 組み込みメソッド ---
    #
    # 呼び出しフレームは作りません。引数は R[a+1] から連続して並び、結果は
    # R[a] に返るため、その場で計算して置き換えるだけで済みます。
    #
    # メソッド名はホスト側で番号に解決してシンボル表に載せてあります。
    # VM は文字列を持たず、整数の分岐だけで振り分けます。

    # R[a] = R[a].メソッド(R[a+1])
    # **組み込みとユーザー定義の両方をここで振り分けます。**
    #
    # レシーバを書かない呼び出し (OP_SSEND) も、self をレシーバ位置に置いて
    # からここへ来ます。分けて書いていたころは振り分けが 2 度展開され、
    # KV 全体の 14% を占めていました。
    def send_method(name, sym_name, argc_name, unknown_code, type_code, zero_code,
                    heap_code, depth_code)
      method_table_lookup(sym_name)
      if_("Z4 <> #{SYMBOL_KIND_METHOD}") do
        note "メソッド名でないシンボルへの呼び出し"
        vm_error(unknown_code)
      end
      line "Z3 = Z3 + 1"
      line "Z6 = #{fixed_at(3)}   ' ユーザー定義メソッドID"

      # **レシーバのアドレスは枝に入る前に載せます。** どちらの枝も読みます —
      # 組み込みは型の検査と計算に、ユーザー定義はクラスの行を引くために。
      # 組み込みの枝の中で載せていたので、ユーザー定義ではその行を通らず、
      # Z に残っていたバイトコードのアドレスをタグとして読んでいました
      # (クラスでもオブジェクトでもないと見えるので 0 行目 = main に落ちる)。
      reg_slot(name)

      if_else_block("Z5 <> #{METHOD_NONE}") do
        note "組み込みメソッド。フレームを積まずその場で計算する"
        builtin_dispatch(name, argc_name, unknown_code, type_code, zero_code, heap_code,
                         depth_code)
      end
      call_user_method(name, argc_name, unknown_code, depth_code)
      end_block
    end

    # Z5 (メソッド番号) と Z8 (引数の数) を読んだ後の共通部分
    def builtin_dispatch(name, argc_name, unknown_code, type_code, zero_code, heap_code,
                         depth_code)
      note "new だけは引数の数を突き合わせない。クラスごとに違うので"
      note "initialize の OP_ENTER に任せる"
      if_("Z5 <> #{METHOD_NEW}") do
        if_("#{operand(argc_name)} <> Z8") do
          note "引数の数が定義と違う"
          note "オペランドは位置引数とキーワード引数の数を4ビットずつ詰めたもの。"
          note "普通の呼び出しでは引数の数と一致し、スプラットやキーワード付きは弾かれる"
          vm_error(unknown_code)
        end
      end

      dest = reg_slot(name)
      rhs = reg_next_slot(name)

      check_receiver_type(dest, type_code)

      first = true
      dispatch_branches.each do |codes, cond|
        chain_head(first, cond)
        first = false
        indent
        note codes.map { |code| METHOD_NAMES.fetch(code) }.join(" / ")
        method_body(codes.first, name, dest, rhs, type_code, zero_code, heap_code,
                    argc_name, depth_code, unknown_code)
        dedent
      end
      line "ELSE"
      indent
      note "未対応のメソッド (ブロックを取るメソッドをブロック無しで呼んだ場合も含む)"
      vm_error(unknown_code)
      dedent
      line "END IF"
    end

    # 組み込みメソッドの振り分けの枝。[[メソッド番号...], 条件] の並び
    #
    # **述語 3 つは 1 つの枝です。** 中身は `blockless_predicate` が Z5 を見て
    # 答えを分ける同じコードなので、番号ごとに並べると**同じ 180 行が 3 つ**
    # 並びます (まとめる前の vm_09_group5 はこれで 370 行ふくらんでいました)。
    #
    # **条件は番号の範囲 1 つ**です。述語の番号が連続していることだけが前提で、
    # 崩れたらここで止めます (番号を増やすときに気付けるように)。
    #
    # **以前は下限 (`Z5 >= 29`) だけで受けていました。** 述語が番号の末尾
    # だったためです。`sub` (32) を後ろに足したときに上限を足しました。
    def dispatch_branches
      codes = plain_methods.keys
      predicates = codes & PREDICATE_METHODS
      branches = (codes - PREDICATE_METHODS).map { |code| [[code], "Z5 = #{code}"] }
      return branches if predicates.empty?

      unless predicates == PREDICATE_METHODS &&
             predicates == (predicates.min..predicates.max).to_a
        raise ArgumentError,
              "述語は連続した番号で揃っている前提です (#{predicates.inspect})"
      end

      branches << [predicates, in_range("Z5", predicates.min, predicates.max)]
    end

    # メソッド番号からレシーバに要求される型を検査する
    #
    # 番号もタグも連続した区分に並べてあるので、範囲比較だけで済みます。
    # 区分の並びは METHOD_RECEIVER_GROUPS。**最後の区分は上限が要りません。**
    def check_receiver_type(recv, type_code)
      note "メソッド番号の区分ごとにレシーバのタグの範囲を見る (METHOD_RECEIVER_GROUPS)"
      note "#{METHOD_NUMERIC_MIN} 未満 (!= と !) はどの型でも呼べる"
      if_("Z5 >= #{METHOD_NUMERIC_MIN}") do
        first = true
        METHOD_RECEIVER_GROUPS.each do |max_code, tag_min, tag_max, label|
          if max_code
            chain_head(first, "Z5 <= #{max_code}")
          else
            line "ELSE"
          end
          first = false
          indent
          note "#{label} (タグ #{tag_min}#{tag_min == tag_max ? '' : "-#{tag_max}"})"
          # **外れていたら 1 つの IF で弾きます。** 上と下を別々の IF で
          # 見ていたので、区分ごとに 5 行ぶん余っていました (`OR` でつなげる)
          if tag_min == tag_max
            if_("#{recv.tag} <> #{tag_min}") { vm_error(type_code) }
          else
            if_(out_of_range(recv.tag, tag_min, tag_max)) { vm_error(type_code) }
          end
          dedent
        end
        line "END IF"
      end
    end

    # --- 真偽判定 ---
    #
    # Ruby で偽なのは nil と false だけ。0 も空文字列も真。
    # タグの並び順がそのまま境界になっている (TT_FALSY_MAX 以下が偽)。

    def if_truthy(name, &block) = if_("#{reg_tag(name)} > #{TT_FALSY_MAX}", &block)
    def if_falsy(name, &block)  = if_("#{reg_tag(name)} <= #{TT_FALSY_MAX}", &block)
    def if_nil(name, &block)    = if_("#{reg_tag(name)} = #{TT_NIL}", &block)

    # 16ビットオペランドを符号付きとして解釈する
    #
    # **やり方は機種によります。** KV のデバイスは符号なしなので引いて
    # 直します。ビット列は同じですが、PC への加算が 16 ビットの剰余演算に
    # なることで後方ジャンプが成立します。
    def normalize_signed16(name)
      devices.normalize_signed16(operand(name))
    end

    def jump_relative(name)
      line "#{pc} = #{pc} + #{operand(name)}"
    end

    # 累計実行命令数を 1 増やす
    #
    # 命令ごとに走るので、費用がそのままスキャンタイムに乗ります。
    # `EM3.L:Z9 = EM3.L:Z9 + 1` と書かず INC を使うのはこのためです。
    def count_step
      line "INC(#{state_long(layout.step_count_addr)})   ' 累計実行命令数"
    end

    def vm_finish
      line "#{status} = #{VM_FINISHED}"
      line "BREAK"
    end

    def vm_error(code)
      line "#{status} = #{VM_ERROR}"
      line "#{error} = #{code}"
      line "BREAK"
    end

    # --- VM 状態・スクラッチ ---

    def pc     = state(layout.pc_addr)
    def status = state(layout.status_addr)
    def opcode = state(layout.current_opcode_addr)
    def error  = state(layout.error_addr)

    def scratch_lo  = state(layout.temp32_addr)
    def scratch_hi  = state(layout.temp32_addr + 1)
    def scratch32   = state_long(layout.temp32_addr)
    def scratch32_b = state_long(layout.temp32_b_addr)

    # 2つ目のスクラッチを実数として見たもの (デバイス書き込みの型合わせ用)
    def scratch_float = devices.state_float(layout.temp32_b_addr)

    # --- オペランドフェッチ (命令形式から生成) ---

    # 命令形式に従ってオペランドを読む
    #
    # **b だけは `OP_EXT2` の旗を見ます。** 旗が立っていたら 2 バイト目も
    # 読んで合成します (mruby は b が 255 を超えるとそう出します)。
    #
    # **読み終わったら旗を落とします。** `OP_EXT2` の枝は自分の取り込みの
    # 後で旗を立てるので、ここで落としても消えません
    def fetch_operands(sizes)
      sizes.each_with_index do |bytes, i|
        target = operand(OPERAND_NAMES[i])
        case bytes
        when 1 then i == 1 ? fetch_byte_or_u16(target) : fetch_byte(target)
        when 2 then fetch_u16(target)
        else        fetch_u24(target)
        end
      end
      line "#{ext2} = 0"
    end

    def ext2 = state(layout.ext2_addr)

    def set_ext2
      note "次の命令の b は 2 バイト (mruby の OP_EXT2)"
      line "#{ext2} = 1"
    end

    # 1 バイト読み、OP_EXT2 の旗が立っていたら 2 バイト目も読む
    def fetch_byte_or_u16(target)
      fetch_byte(target)
      if_("#{ext2} <> 0") do
        note "OP_EXT2: b は 2 バイト (上位が先)"
        line "Z3 = #{target}"
        read_bytecode_into("Z4")
        line "#{target} = Z3 * 256 + Z4"
      end
    end

    # --- デバイスアクセス ---

    # デバイスマッピングテーブルから type / address / access_type / 族フラグを読む
    #
    # Z5 = 種別, Z6 = アドレス, Z8 = アクセス幅, Z1 = デバイス族フラグ
    def device_table_lookup(name)
      note "シンボル表参照 (#{DEVICE_TABLE_STRIDE}ワード/エントリ)"
      line "Z3 = #{operand(name)} * #{DEVICE_TABLE_STRIDE} + #{symbols_offset}"
      line "Z4 = Z3 + 1"
      line "Z5 = #{fixed_at(3)}"
      line "Z6 = #{fixed_at(4)}"
      line "Z7 = Z3 + 2"
      line "Z8 = #{fixed_at(7)}"
      line "Z7 = Z3 + #{DEVICE_TABLE_KIND_OFFSET}"
      line "Z1 = #{fixed_at(7)}   ' シンボル種別"
    end

    # デバイス族の参照値をスロットに置く ($DM を読んだとき)
    #
    # 種別と幅を1ワードに詰める。予備ワードを使うと OP_MOVE が
    # 4ワード目まで複製する必要が出るため。
    def assign_device_ref(slot)
      note "デバイス族。読み書きせず参照値を作る ($DM[i] の $DM の部分)"
      line "#{slot.word(0)} = Z6   ' ベースアドレス"
      line "#{slot.word(1)} = Z5 + Z8 * #{DEVICE_REF_ACCESS_SCALE}   ' 種別 + 幅"
      line "#{slot.tag} = #{TT_DEVICE}"
    end

    # デバイス参照 + 添字から Z5 / Z6 / Z8 を組み立てる
    #
    # device_table_lookup と同じ役割を、テーブルではなくレジスタの値から行う。
    # これで device_dispatch をそのまま使い回せる。
    def device_ref_lookup(ref, index_value, error_code)
      note "デバイス参照から種別・幅・アドレスを取り出す"
      line "Z8 = #{ref.word(1)} / #{DEVICE_REF_ACCESS_SCALE}   ' アクセス幅"
      line "Z5 = #{ref.word(1)} - Z8 * #{DEVICE_REF_ACCESS_SCALE}   ' デバイス種別"
      note "アドレス = ベース + 添字。範囲外は黙って別の場所を読み書きしてしまうため弾く"
      note "**上も下も同じエラーなので 1 つの条件で見ます** (`in_range`)"
      line "#{scratch32} = #{ref.word(0)} + #{index_value}"
      if_else_block(in_range(scratch32, 0, 65_535)) { line "Z6 = #{scratch32}" }
      vm_error(error_code)
      end_block
    end

    # デバイス種別 × アクセス幅の分岐を生成する
    # checked を true にすると、知らない種別の ELSE で `BREAK` を出しません。
    # **`FOR` の中から呼ぶときに使います。** 中の `BREAK` は `FOR` を抜ける
    # だけで命令ループから出られないためです。呼ぶ側が先に種別を確かめます。
    def device_dispatch(mode, slot:, error_code:, checked: false)
      note "デバイスタイプ別#{mode == :read ? '読み取り' : '書き込み'}"
      note "ワードデバイス (EM, DM, ZF): Z8 (access_type) で幅を選ぶ"
      ACCESS_BRANCHES.each { |value, sfx| note "  #{value}=.#{sfx}(#{ACCESS_NAMES.fetch(value)})" }
      note "  それ以外=.#{ACCESS_DEFAULT_SUFFIX}(#{ACCESS_NAMES.fetch(ACCESS_S)}/既定)"
      bit_names = bit_devices.map { |_type, name, _writable| name }.join(", ")
      if mode == :read
        note "ビットデバイス (#{bit_names}): ON→true, OFF→false"
        note "  整数の 1/0 ではなく真偽値。0 は Ruby では真なので、"
        note "  整数にすると if $MR10 が常に成立してしまう"
      else
        note "ビットデバイス (#{bit_names}): 非0→ON, 0→OFF"
        note "  true=1 / false=nil=0 なので値だけで判定できる"
      end

      first = true
      device_set.word_devices.each do |device|
        chain_head(first, "Z5 = #{device.type}")
        first = false
        indent
        word_device_body(mode, device, slot)
        dedent
      end

      # ビットデバイスは幅サフィックスの有無で意味が変わる。
      # 無しなら個別ビット、有りなら整数 (MR 等はビット列、T/C は現在値)。
      device_set.bit_devices.each do |device|
        chain_head(first, "Z5 = #{device.type}")
        first = false
        indent
        if_else_block("Z8 = #{ACCESS_BIT}") do
          bit_device_body(mode, device, slot, error_code: error_code, checked: checked)
        end
        word_device_body(mode, device, slot)
        end_block
        dedent
      end

      line "ELSE"
      indent
      if checked
        note "呼ぶ側が種別を確かめている。ここへは来ない"
      else
        vm_error(error_code)
      end
      dedent
      line "END IF"
    end

    private

    # タグが数値 (整数か実数) かどうかの条件式
    # 型タグが数値かどうかを Z に 0/1 で置く
    #
    # 数値は #{TT_INTEGER} と #{TT_FLOAT} の 2 つだけです。「#{TT_INTEGER} 以上」で
    # 済ませていたころは、その後ろのタグ (シンボル・配列など) まで数値として
    # 通っていました。
    #
    # **範囲は入れ子の IF で見ています。** 「KV スクリプトに AND が無いから」
    # と書いてありましたが**間違いです** (2026-11-27 に利用者から訂正)。
    # `IF (Z1 >= 4) AND (Z1 <= 5) THEN` は書けます — **括弧が要るだけ**で、
    # `AND` の優先度が比較より高いためです。入れ子は書き換えていないだけで、
    # まとめれば 1 か所 2 行短くなります (生成物に 50 か所)。
    def numeric_flag_into(z, tag)
      line "Z#{z} = 0"
      if_(in_range(tag, TT_INTEGER, TT_FLOAT)) { line "Z#{z} = 1" }
      "Z#{z} = 1"
    end

    # 整数どうしの除算 (Ruby と同じ切り下げ、0除算はエラー停止)
    #
    # KV スクリプトの / は 0 方向へ切り捨てる (-7 / 2 = -3、実機で確認済み)。
    # Ruby は切り下げ (-4) なので、符号が異なり余りが出る場合に 1 を引く。
    def integer_div(dest, lhs, rhs, error_code)
      if_else_block(cmp(:ne, rhs, const(0))) do
        note "Ruby の整数除算は切り下げ。KV の / は0方向へ切り捨てるため補正する"
        line "#{scratch32} = #{lhs}       ' 被除数を退避"
        line "#{dest.value} = #{binop(:div, lhs, rhs)}"
        line "#{scratch32_b} = #{scratch32} - #{dest.value} * #{rhs}   ' 余り"
        if_("#{scratch32_b} <> 0") do
          note "符号が異なるときだけ切り下げになる"
          if_else_block("#{scratch32} < 0") do
            if_("#{rhs} > 0") { line "#{dest.value} = #{dest.value} - 1" }
          end
          if_("#{rhs} < 0") { line "#{dest.value} = #{dest.value} - 1" }
          end_block
        end
        line "#{dest.tag} = #{TT_INTEGER}"
      end
      vm_error(error_code)
      end_block
    end

    # 実数が絡む除算
    #
    # Ruby の 1.0 / 0 は Infinity で例外にならない。一方 KV スクリプトで
    # 0 除算を実行すると軽度エラー CR2012 が出て代入先も更新されない
    # (実機で確認済み)。そこで除数が 0 のときは除算を実行せず、
    # IEEE754 のビット列を直接書き込む。
    def float_div(dest, lhs, rhs)
      if_else_block(cmp(:ne, rhs, const(0))) do
        line "#{dest.float} = #{binop(:div, lhs, rhs)}"
      end
      note "0 除算。KV の / は CR2012 を出すため実行せず、"
      note "IEEE754 の無限大 / 非数のビット列を直接置く"
      note "代入先は被除数と同じレジスタなので、先に符号から上位ワードを決める。"
      note "被除数を書き換えてから符号を見ると、低位ワードを消した時点で"
      note "整数の 1-65535 が 0 になり、+Infinity が NaN になる"
      line "#{scratch_lo} = #{FLOAT_NAN_HI}   ' 既定は NaN (0.0 / 0.0)"
      if_("#{lhs} > 0") { line "#{scratch_lo} = #{FLOAT_POS_INF_HI}   ' +Infinity" }
      if_("#{lhs} < 0") { line "#{scratch_lo} = #{FLOAT_NEG_INF_HI}   ' -Infinity" }
      line "#{dest.word(0)} = 0"
      line "#{dest.word(1)} = #{scratch_lo}"
      end_block
      line "#{dest.tag} = #{TT_FLOAT}"
    end

    # --- 組み込みメソッドの本体 ---

    # Class#new。オブジェクトを確保して initialize を呼ぶ
    #
    # **レシーバはクラスです** (`TT_CLASS`)。プールのスロットを 1 つ取り、
    # 見出しにクラス番号を入れ、値スロットをインスタンス変数に使います。
    #
    # **`initialize` があれば呼びます。** 戻り値で上書きされないよう、
    # 専用のフレーム種別 (`FRAME_KIND_NEW`) を積みます。
    def new_object(name, rhs, argc_name, unknown_code, type_code, heap_code,
                   depth_code)
      dest = reg_slot(name)
      note "**組み込みクラスは作るものが違う。** メソッド表の行も持たない"
      if_else_block("#{dest.tag} = #{TT_BUILTIN_CLASS}") do
        new_builtin(name, dest, rhs, argc_name, unknown_code, type_code, heap_code)
      end
      note "クラス番号を控える。R[a] はオブジェクトで上書きする"
      line "Z8 = #{dest.word(0)}"
      alloc_check(heap_code)
      alloc_header_into(3)
      line "#{word_at(3, MemoryLayout::OBJECT_CLASS)} = Z8   ' クラス番号"
      note "インスタンス変数は未代入 (TT_EMPTY) から始める"
      line "Z4 = Z3 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
      line "Z5 = Z4 + #{layout.max_array_len * SLOT_WORDS - 1}"
      line "FOR Z6 = Z4 TO Z5"
      indent
      line "#{word_at(6)} = 0"
      dedent
      line "NEXT"
      note "**値は スロット + 1。** 0 は main なのでスロット 0 と区別が付かない"
      alloc_commit(dest, TT_OBJECT, offset: 1)

      note "initialize があれば呼ぶ。名前の ID はホストが load で書いている"
      if_("#{state(layout.init_method_id_addr)} <> 0") do
    line "Z3 = Z8 * #{layout.max_methods} + #{state(layout.init_method_id_addr)} + " \
         "#{layout.offset_of(layout.method_table_base)} + Z#{Z_INSTANCE}"
    line "Z5 = #{word_at(3)}   ' initialize の irep"
    if_("Z5 <> #{METHOD_UNDEFINED}") do
      push_frame(depth_code, "#{operand(name)} * #{SLOT_WORDS}",
                 outer: MemoryLayout::FRAME_NONE,
                 kind: MemoryLayout::FRAME_KIND_NEW)
      line "#{state(layout.call_argc_addr)} = #{operand(argc_name)}"
      switch_to_irep("Z5", depth_code)
      line "#{pc} = 0"
    end
  end
  end_block
end

    # Array.new / Hash.new
    #
    # **引数の数はここで見ます。** `new` は表と突き合わせません
    # (クラスごとに違うため) ので、組み込みは自分で数えます。
    #
    # **Z の割り当て**: Z1 = R[a] (レシーバ)、Z2 = R[a+1] (大きさ)、
    # Z3 = R[a+2] (埋める値)、Z4 = 見出し、Z5 = 要素数、Z6-Z8 = 写す用。
    # 回収は Z6 / Z7 を借りて返すので、Z5 は生き残ります。
    def new_builtin(name, dest, rhs, argc_name, unknown_code, type_code, heap_code)
      if_else_block("#{dest.word(0)} = #{BUILTIN_CLASS_HASH}") do
        note "**Hash.new は引数を取れません。** 既定値 (Hash.new(0)) を"
        note "覚える場所が無いためです (見出しの空きが 1 ワードしかない)"
        if_("#{operand(argc_name)} <> 0") { vm_error(unknown_code) }
        new_empty_hash(dest, heap_code)
      end
      new_filled_array(name, dest, rhs, argc_name, unknown_code, type_code,
                       heap_code)
      end_block
    end

    # Array.new / Array.new(n) / Array.new(n, v)
    def new_filled_array(name, dest, rhs, argc_name, unknown_code, type_code,
                         heap_code)
      if_("#{operand(argc_name)} > 2") do
        note "Array.new が取るのは 0-2 個"
        vm_error(unknown_code)
      end
      note "**大きさは R[a+1] (枝の外で載せてある rhs)。** ここで載せ直すと"
      note "「別の枝でアドレスを載せた」で生成器が止まります"
      size = rhs
      note "埋める値は R[a+2]。`[]` が使う鍵とは別にします (同じ理由)"
      fill = devices.reg_slot([:new_fill, name], "#{operand(name)} + 2", z: Z_VALUE)
      line "Z5 = 0   ' 要素数。引数なしは空配列"
      if_("#{operand(argc_name)} > 0") do
        if_("#{size.tag} <> #{TT_INTEGER}") { vm_error(type_code) }
        if_("#{size.value} < 0") { vm_error(type_code) }
        if_("#{size.value} > #{layout.max_array_len}") do
          note "1 スロットに収まらない大きさ"
          vm_error(heap_code)
        end
        line "Z5 = #{size.value}"
      end
      alloc_check(heap_code)
      alloc_header_into(4)
      line "#{word_at(4, MemoryLayout::ARRAY_LENGTH)} = Z5"
      note "要素を埋める。引数が 2 つなら R[a+2]、1 つなら nil"
      note "要素数 0 では 1 つも見ない (0 - 1 が 65535 になるのも避ける)"
      if_("Z5 > 0") do
        line "Z6 = Z5 - 1"
        line "FOR Z7 = 0 TO Z6"
        indent
        line "Z8 = Z7 * #{SLOT_WORDS} + Z4 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        element = slot_on(8)
        if_else_block("#{operand(argc_name)} = 2") do
          copy_slot(from: fill, to: element)
        end
        line "#{element.value} = 0"
        line "#{element.tag} = #{TT_NIL}"
        end_block
        dedent
        line "NEXT"
      end
      alloc_commit(dest, TT_ARRAY)
    end

    # Hash.new。**配列 2 本を組の数 0 で取ります** (`{}` と同じ形)
    def new_empty_hash(dest, heap_code)
      note "ハッシュは配列 2 本。**別々に取る。** 回収が返すスロットは連続しない"
      alloc_check(heap_code)
      alloc_header_into(2)
      line "#{word_at(2, MemoryLayout::ARRAY_LENGTH)} = 0"
      note "**レジスタへ書くまで守る。** 2 本目の確保が回収を起こしたとき、"
      note "1 本目はまだどのレジスタからも届かない"
      line "#{gc_pinned} = #{gc_found} + 1"
      alloc_bump
      alloc_check(heap_code)
      alloc_header_into(3)
      line "#{word_at(3, MemoryLayout::ARRAY_LENGTH)} = 0"
      alloc_bump
      line "#{dest.word(0)} = #{gc_pinned} - 1   ' 鍵の配列"
      line "#{dest.word(1)} = #{gc_found}   ' 値の配列"
      line "#{dest.tag} = #{TT_HASH}"
      note "レジスタから届くようになったので守りを解く"
      line "#{gc_pinned} = 0"
    end

    # 探索の行をクラス番号から求めて Z<z> に置く
#
# **メソッド表は クラス × 名前**です。行はレシーバ (OP_DEF では定義先) の
# クラスで決まり、クラスでもオブジェクトでもなければ main の 0 行目を
# 見ます。`3.times` のブロックの中では R[0] がレシーバ (整数) になって
# self が残らないため、`OP_SSEND` のレシーバが整数で届きます。
# 1 本の表だったころと同じ行なので、いまのプログラムの動きは変わりません。
    def class_row_into(z, name, singleton: false, unknown_code: nil)
      slot = reg_slot(name)
      note "探索の行。レシーバのクラス (main は 0 行目)"
      line "Z#{z} = 0"
      if_("#{slot.tag} = #{TT_CLASS}") do
        if singleton
          note "レシーバがクラスそのもの。クラスメソッドの行を引く"
          line "Z3 = #{fixed_offset(layout.class_table_base)} + #{slot.word(0)}"
          line "Z#{z} = #{fixed_at(3)}"
          if_("Z#{z} = #{CLASS_SINGLETON_NONE}") do
            note "このクラスに def self. が無い"
            vm_error(unknown_code)
          end
        else
          line "Z#{z} = #{slot.word(0)}"
        end
      end
      if_("#{slot.tag} = #{TT_OBJECT}") do
        note "オブジェクトは見出しのクラス番号。値は スロット + 1 (0 は main)"
        if_("#{slot.word(0)} <> 0") do
          line "Z#{z} = (#{slot.word(0)} - 1) * #{layout.array_slot_words} + " \
               "#{block_offset(layout.array_pool_base)}"
          line "Z#{z} = #{word_at(z, MemoryLayout::OBJECT_CLASS)}"
        end
      end
      line "Z#{z} = Z#{z} * #{layout.max_methods}"
    end

    # シンボル表からメソッド番号・引数の数・種別を読む
    #
    # Z5 = メソッド番号, Z8 = 引数の数, Z4 = 種別
    # Z1 / Z2 は使わない。この後レジスタスロットの参照に使うため。
    def method_table_lookup(name)
      note "シンボル表参照 (#{DEVICE_TABLE_STRIDE}ワード/エントリ)"
      line "Z3 = #{operand(name)} * #{DEVICE_TABLE_STRIDE} + #{symbols_offset}"
      line "Z5 = #{fixed_at(3)}   ' メソッド番号"
      line "Z7 = Z3 + 2"
      line "Z8 = #{fixed_at(7)}   ' 引数の数"
      line "Z7 = Z3 + #{DEVICE_TABLE_KIND_OFFSET}"
      line "Z4 = #{fixed_at(7)}   ' シンボル種別"
    end

    def method_body(code, name, dest, rhs, type_code, zero_code, heap_code,
                    argc_name = nil, depth_code = nil, unknown_code = nil)
      case code
      when METHOD_NE    then eq_into(dest, rhs, negate: true)
      when METHOD_NOT   then not_into(dest)
      when METHOD_MOD   then mod_into(dest, rhs, type_code, zero_code)
      when METHOD_ABS   then abs_into(dest)
      when METHOD_NEG   then neg_into(dest)
      when METHOD_UPLUS then note "+x は何もしない (Ruby と同じ)"
      when METHOD_TO_I  then to_i_into(dest)
      when METHOD_TO_F  then to_f_into(dest)
      when METHOD_FLOOR then floor_into(dest)
      when METHOD_ROUND then round_into(dest)
      when METHOD_BIT_AND then bit_op_into(dest, rhs, "AND", type_code)
      when METHOD_BIT_OR  then bit_op_into(dest, rhs, "OR", type_code)
      when METHOD_BIT_XOR then bit_op_into(dest, rhs, "XOR", type_code)
      when METHOD_BIT_NOT then bit_not_into(dest, type_code)
      when METHOD_SHIFT_R then shift_into(dest, rhs, false, type_code)
      when METHOD_LENGTH then length_into(dest)
      when METHOD_EMPTY_P then empty_into(dest)
      when METHOD_CONCAT then concat_into(dest, rhs, type_code, heap_code)
      when METHOD_PUSH   then push_into(dest, rhs, heap_code)
      when METHOD_KEY_P  then key_p_into(dest, rhs)
      when METHOD_KEYS   then hash_column_into(dest, Z_HASH_KEYS, heap_code)
      when METHOD_VALUES then hash_column_into(dest, Z_HASH_VALUES, heap_code)
      when METHOD_SLICE  then slice_into(dest, rhs, reg_third_slot(name, :slice),
                                         type_code, heap_code)
      when METHOD_SUB    then sub_string(dest, rhs, reg_third_slot(name, :sub),
                                         type_code, heap_code)
      when METHOD_NEW    then new_object(name, rhs, argc_name, unknown_code,
                                         type_code, heap_code, depth_code)
      when *PREDICATE_METHODS
        blockless_predicate(name, dest, argc_name, depth_code)
      else raise ArgumentError, "組み込みメソッドの本体がありません (#{code})"
      end
    end

    # R[a].length / R[a].size。レシーバの型が区分に合うことは検査済み
    #
    # ハッシュの組の数は鍵の配列の見出しにあります。値スロットの読み方が
    # 配列と違う (下位ワードだけがスロット番号) ため、型で分けます。
    #
    # **文字列だけは見出しの数 (バイト数) をそのまま返しません。** Ruby の
    # `length` は文字数なので、切れ目を数えます。
    def length_into(dest)
      if_else_block("#{dest.tag} = #{TT_HASH}") { hash_keys_into_z(dest) }
      array_slot_into_z(dest)
      if_("#{dest.tag} = #{TT_STRING}") do
        note "文字列は文字数を返す。バイト数ではない"
        line "#{str_target} = #{str_no_target}   ' 数えるだけ"
        scan_string_characters
        line "#{scratch32_b} = #{str_count}"
      end
      end_block
      line "#{dest.value} = #{scratch32_b}"
      line "#{dest.tag} = #{TT_INTEGER}"
    end

    # R[a].empty?
    #
    # 長さが 0 かどうかだけなので、**文字列でも切れ目を数える必要はありません。**
    # バイト数が 0 なら文字数も 0 です。
    def empty_into(dest)
      if_else_block("#{dest.tag} = #{TT_HASH}") { hash_keys_into_z(dest) }
      array_slot_into_z(dest)
      end_block
      if_else_block("#{scratch32_b} = 0") { assign_bool(dest, true) }
      assign_bool(dest, false)
      end_block
    end

    # ブロック無しの述語 (`a.any?` / `a.all?` / `a.none?`)
    #
    # **`a.all?` は `a.all? { |x| x }` と同じ意味です。** 中身をそのまま返す
    # ブロックを渡したものとして回すので、**判定はブロック付きと同じ
    # `predicate_decision` が受け持ちます** — ここで規則を書き直しません。
    #
    # **ハッシュは反復しません。** Ruby はブロック無しのとき `[鍵, 値]` の
    # 配列を見るので、中身がどうであれ常に真です。組の数だけ真が並んで
    # いるのと同じで、`any?` は空でないか、`all?` は常に真、`none?` は空か
    # になります。**鍵をそのまま渡すと `{nil => 1}.all?` が偽になります。**
    def blockless_predicate(name, dest, argc_name, depth_code)
      if_else_block("#{dest.tag} = #{TT_HASH}") do
        hash_keys_into_z(dest)
        note "組は常に真。打ち切る値が真の側だけ、空かどうかで分かれる"
        each_predicate_kind do |code, kind|
          stop_on_true, stopped = MemoryLayout::PREDICATE_RULES.fetch(kind)
          kind_name = MemoryLayout::FRAME_KIND_NAMES.fetch(kind)
          if_("Z5 = #{code}") do
            unless stop_on_true
              note "#{kind_name}: 組は真なので打ち切らない。常に #{!stopped}"
              next assign_bool(dest, !stopped)
            end
            note "#{kind_name}: 1 組でもあれば #{stopped}、空なら #{!stopped}"
            if_else_block("#{scratch32_b} = 0") { assign_bool(dest, !stopped) }
            assign_bool(dest, stopped)
            end_block
          end
        end
      end

      note "配列は中身を 1 つずつ見ます。**恒等ブロックを渡したものとして**"
      note "反復に入れるので、フレームも判定もブロック付きと同じ道です"
      array_slot_into_z(dest)
      note "0 から 要素数-1 まで (iteration_range のコレクションの枝と同じ)"
      line "#{scratch32} = 0"
      line "#{scratch32_b} = #{scratch32_b} - 1"
      if_else_block("#{scratch32} <= #{scratch32_b}") do
        enter_iteration(name, argc_name, depth_code, identity: true)
      end
      note "空の配列。1 回も回らないのでここで答えが決まる"
      each_predicate_kind do |code, kind|
        stopped = MemoryLayout::PREDICATE_RULES.fetch(kind)[1]
        if_("Z5 = #{code}") do
          note "#{MemoryLayout::FRAME_KIND_NAMES.fetch(kind)}: 空なら #{!stopped}"
          assign_bool(dest, !stopped)
        end
      end
      end_block
      end_block
    end

    # R[a] << R[a+1]
    #
    # **整数なら左シフト、文字列なら中身を継ぎ足し、配列なら末尾に足します。**
    # Ruby と同じです。文字列と配列はレシーバ自身を返すので R[a] はそのまま。
    #
    # 区分の検査はタグ #{'%d'} から #{'%d'} までしか見ていません (整数と配列が
    # 離れているため)。実数とシンボルはここで弾きます。
    def concat_into(dest, rhs, type_code, heap_code)
      line "IF #{dest.tag} = #{TT_INTEGER} THEN"
      indent
      shift_into(dest, rhs, true, type_code)
      dedent
      line "ELSE IF #{dest.tag} = #{TT_STRING} THEN"
      indent
      note "文字列は中身を継ぎ足す"
      append_string_slots(dest, rhs, type_code, heap_code)
      dedent
      line "ELSE IF #{dest.tag} = #{TT_ARRAY} THEN"
      indent
      push_into(dest, rhs, heap_code)
      dedent
      line "ELSE"
      indent
      note "実数とシンボルは区分の範囲に入ってしまうのでここで弾く"
      vm_error(type_code)
      end_block
    end

    # R[a].key?(R[a+1])。鍵があるかどうかだけを返す
    def key_p_into(dest, rhs)
      hash_keys_into_z(dest)
      find_hash_key(rhs)
      if_else_block("#{scratch32} < 0") { assign_bool(dest, false) }
      assign_bool(dest, true)
      end_block
    end

    # R[a].keys / R[a].values
    #
    # Ruby と同じく新しい配列を返します。**プールを 1 スロット使う**ので、
    # ループの中で呼び続けると使い切ります。配列リテラルと同じ制約です。
    #
    # source_z は写す元の見出しが載っている Z (鍵か値のどちらか)。
    def hash_column_into(dest, source_z, heap_code)
      alloc_check(heap_code)
      hash_slots_into_z(dest)
      note "新しいスロットの見出し。組の数がそのまま要素数になる"
      alloc_header_into(2)
      line "#{word_at(2, MemoryLayout::ARRAY_LENGTH)} = #{scratch32_b}"
      note "写す。組の数 0 (空ハッシュ) では引き算もしない"
      if_("#{scratch32_b} > 0") do
        line "Z8 = #{scratch32_b}"
        line "Z8 = Z8 - 1"
        line "FOR Z6 = 0 TO Z8"
        indent
        line "Z7 = Z6 * #{SLOT_WORDS} + Z#{source_z} + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        line "Z3 = Z6 * #{SLOT_WORDS} + Z2 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        copy_slot(from: slot_on(7), to: slot_on(3))
        dedent
        line "NEXT"
      end
      note "R[a] はハッシュから配列に変わる。値ワードを 32 ビットで書くので"
      note "上位に入っていた値の配列のスロット番号も消える"
      alloc_commit(dest, TT_ARRAY)
    end

    # R[a] << R[a+1] / R[a].push(R[a+1])
    #
    # Ruby はレシーバ自身を返すので、R[a] は配列のままにします。
    def push_into(dest, rhs, heap_code)
      array_slot_into_z(dest)
      if_("#{scratch32_b} >= #{layout.max_array_len}") do
        note "1 スロットの容量がいっぱい"
        vm_error(heap_code)
      end
      note "末尾に足して要素数を 1 増やす"
      line "#{scratch32} = #{scratch32_b}"
      element = array_element_into_z
      line "#{element.value} = #{rhs.value}"
      line "#{element.tag} = #{rhs.tag}"
      line "Z6 = #{scratch32_b}"
      line "#{word_at(Z_ARRAY_SLOT, MemoryLayout::ARRAY_LENGTH)} = Z6 + 1"
    end

    # --- ビット演算 ---
    #
    # KV スクリプトは `AND` / `OR` / `XOR` / `NOT` をワードの演算子として書けます。
    # **条件式の連結には使えません** (そちらは入れ子の IF にしています)。
    # シフトは `SLA(元, 桁数, 先)` / `SRA(元, 桁数, 先)` の文です。
    #
    # 整数だけです。実数を渡すと止まります。ビット列に意味を持たせるのは
    # 整数のときだけで、実数のビット列を触っても使い道がありません。

    # R[a] = R[a] <演算> R[a+1] (& | ^)
    def bit_op_into(dest, rhs, operator, type_code)
      both_integers(dest, rhs, type_code) do
        devices.bit_op(dest.value, dest.value, operator, rhs.value)
      end
    end

    # R[a] = ~R[a]
    #
    # **KV にワードの `NOT` はありません。** 2 の補数から作ります。
    # `~x` は `-x - 1` なので、`NEG` で符号を反転してから 1 引きます。
    def bit_not_into(dest, type_code)
      if_("#{dest.tag} <> #{TT_INTEGER}") { vm_error(type_code) }
      emit_bit_not(dest.value, dest.value)
    end

    # target = ~source (`~x` = `-x - 1`)
    def emit_bit_not(target, source)
      line "#{target} = NEG(#{source})"
      line "#{target} = #{target} - 1   ' ~x = -x - 1"
    end

    # R[a] = R[a] << R[a+1] / R[a] >> R[a+1]
    #
    # **Ruby は桁数が負なら向きが逆になります** (`a << -1` は `a >> 1`)。
    # 32 桁以上ずらすと左は 0、右は符号で埋まります。そこまで合わせます。
    # 合わせないと `SLA` / `SRA` に範囲外の桁数が渡り、何が返るか分かりません。
    def shift_into(dest, rhs, left, type_code)
      both_integers(dest, rhs, type_code) do
        line "#{scratch32_b} = #{rhs.value}   ' 桁数"
        if_else_block("#{scratch32_b} < 0") do
          note "桁数が負なら向きが逆 (Ruby と同じ)"
          line "#{scratch32_b} = 0 - #{scratch32_b}"
          emit_shift(dest, !left)
        end
        emit_shift(dest, left)
        end_block
      end
    end

    # 桁数は scratch32_b。`SLA` / `SRA` は `結果 = SLA(元, 桁数)` の形
    #
    # 右シフトは**負の値をビット反転で挟みます**。**`SRA` / `SHR` は論理
    # シフト**で、負の値をそのままずらすと 0 で埋まって大きな正の数になり
    # ます。Ruby の `>>` は符号を保つので、これでは合いません。
    #
    # `~((~v) >> n)` なら符号が保たれます。正の値では論理と算術が一致する
    # ので、反転して正にしてからずらせばよいためです。**この挟み込みは
    # 省けません。**
    #
    # 左シフトは論理と算術で結果が同じなのでそのままです。
    def emit_shift(dest, left)
      if_else_block("#{scratch32_b} >= 32") do
        note "全部ずれる。左は 0、右は符号で埋まる"
        if left
          line "#{dest.value} = 0"
        else
          if_else_block("#{dest.value} < 0") { line "#{dest.value} = -1" }
          line "#{dest.value} = 0"
          end_block
        end
      end
      if left
        devices.shift(dest.value, scratch32_b, left: true)
      else
        if_else_block("#{dest.value} < 0") do
          note "負は反転して正にしてからずらし、戻す。符号が保たれる"
          emit_bit_not(scratch32, dest.value)
          devices.shift(scratch32, scratch32_b, left: false)
          emit_bit_not(dest.value, scratch32)
        end
        devices.shift(dest.value, scratch32_b, left: false)
        end_block
      end
      end_block
    end

    # 両方が整数のときだけ本体を出す。片方でも違えば止まる
    def both_integers(dest, rhs, type_code)
      if_("#{dest.tag} <> #{TT_INTEGER}") { vm_error(type_code) }
      if_("#{rhs.tag} <> #{TT_INTEGER}") { vm_error(type_code) }
      yield
      line "#{dest.tag} = #{TT_INTEGER}"
    end

    # R[a] = R[a][R[a+1], R[a+2]] (デバイス参照から配列を作る)
    #
    # `$DML[100, 3]` は DM100・DM102・DM104 を読んで 3 要素の配列にします。
    # **刻みは幅で決まります。** 書く向き (`$DM100 = a`) と同じ規則です。
    #
    # Ruby の `a[i, n]` に合わせて、個数が負なら `nil` を返します。0 なら
    # 空の配列です。**プールを 1 スロット使います。**
    #
    # 書く向きの `$DML[100, 3] = a` は入れていません。Ruby は範囲を置き換えて
    # 長さを変えますが、デバイスは長さが固定なので同じ意味になりません。
    # 並べて書くだけなら `$DM100 = a` があります。
    def slice_into(dest, rhs, count, type_code, heap_code)
      if_("#{count.tag} <> #{TT_INTEGER}") { vm_error(type_code) }
      if_("#{rhs.tag} <> #{TT_INTEGER}") { vm_error(type_code) }

      note "デバイス参照から種別と幅を取り出す"
      line "Z8 = #{dest.word(1)} / #{DEVICE_REF_ACCESS_SCALE}   ' アクセス幅"
      line "Z5 = #{dest.word(1)} - Z8 * #{DEVICE_REF_ACCESS_SCALE}   ' デバイス種別"
      note "個別ビットは読めない。1 要素が何ビットか決まらない"
      if_("Z8 = #{ACCESS_BIT}") { vm_error(type_code) }
      check_known_device(type_code)

      note "刻み。幅のワード数、ビットデバイスならその 16 倍"
      line "#{str_limit} = 1"
      ACCESS_WORDS.select { |_, words| words > 1 }.each_key do |access|
        if_("Z8 = #{access}") { line "#{str_limit} = #{ACCESS_WORDS.fetch(access)}" }
      end
      if_("Z5 > #{last_word_type}") { line "#{str_limit} = #{str_limit} * 16" }

      line "#{scratch32_b} = #{count.value}   ' 個数"
      line "#{str_temp} = #{dest.word(0)} + #{rhs.value}   ' 読み始め"

      if_else_block("#{scratch32_b} < 0") do
        note "個数が負なら nil (Ruby と同じ)"
        set_slot_nil(dest)
      end
      if_("#{scratch32_b} > #{layout.max_array_len}") do
        note "1 スロットの容量を超える個数"
        vm_error(heap_code)
      end
      alloc_check(heap_code)

      alloc_header_into(4)
      line "#{word_at(4, MemoryLayout::ARRAY_LENGTH)} = #{scratch32_b}"
      if_("#{scratch32_b} > 0") do
        line "Z7 = #{scratch32_b}"
        line "Z7 = Z7 - 1"
        line "FOR #{str_index} = 0 TO Z7"
        indent
        line "Z6 = #{str_index} * #{str_limit} + #{str_temp}   ' 読み先"
        line "Z3 = #{str_index} * #{SLOT_WORDS} + Z4 + #{MemoryLayout::ARRAY_HEADER_WORDS}"
        device_dispatch(:read, slot: slot_on(3), error_code: type_code, checked: true)
        dedent
        line "NEXT"
      end
      note "R[a] はデバイス参照から配列に変わる"
      alloc_commit(dest, TT_ARRAY)
      end_block
    end

    # !R[a]。偽なら true、それ以外は false
    def not_into(dest)
      if_else_block("#{dest.tag} > #{TT_FALSY_MAX}") { assign_bool(dest, false) }
      assign_bool(dest, true)
      end_block
    end

    # R[a] % R[a+1]。整数どうしのみ
    #
    # Ruby の % は商を切り下げた余りで、符号は除数に合います (-7 % 3 = 2)。
    # KV の / は 0 方向へ切り捨てるため、符号が違うときに除数を足して補正します。
    def mod_into(dest, rhs, type_code, zero_code)
      note "整数どうしのみ。実数の % は未対応"
      if_else_block("#{rhs.tag} = #{TT_INTEGER}") do
        if_else_block("#{dest.tag} = #{TT_INTEGER}") do
          integer_mod(dest, rhs, zero_code)
        end
        vm_error(type_code)
        end_block
      end
      vm_error(type_code)
      end_block
    end

    def integer_mod(dest, rhs, zero_code)
      if_else_block(cmp(:ne, rhs.value, const(0))) do
        line "#{scratch32} = #{dest.value}       ' 被除数を退避"
        line "#{dest.value} = #{binop(:div, dest.value, rhs.value)}   ' 0方向へ切り捨てた商"
        line "#{scratch32_b} = #{scratch32} - #{dest.value} * #{rhs.value}   ' 余り"
        if_("#{scratch32_b} <> 0") do
          note "符号が違うときだけ除数を足して符号を合わせる"
          if_else_block("#{scratch32} < 0") do
            if_("#{rhs.value} > 0") { line "#{scratch32_b} = #{scratch32_b} + #{rhs.value}" }
          end
          if_("#{rhs.value} < 0") { line "#{scratch32_b} = #{scratch32_b} + #{rhs.value}" }
          end_block
        end
        line "#{dest.value} = #{scratch32_b}"
        line "#{dest.tag} = #{TT_INTEGER}"
      end
      vm_error(zero_code)
      end_block
    end

    # 絶対値。型は変わらない
    # R[a] = -R[a]
    #
    # **mruby は `-x` を `x.-@()` にします。** リテラルは畳み込まれるので、
    # ここへ来るのは変数や式に付けたときだけです。整数と実数の両方を受けます。
    def neg_into(dest)
      if_else_block("#{dest.tag} = #{TT_FLOAT}") do
        line "#{dest.float} = 0 - #{dest.float}"
      end
      line "#{dest.value} = 0 - #{dest.value}"
      end_block
    end

    def abs_into(dest)
      if_else_block("#{dest.tag} = #{TT_FLOAT}") do
        if_("#{dest.float} < 0") { line "#{dest.float} = 0 - #{dest.float}" }
      end
      if_("#{dest.value} < 0") { line "#{dest.value} = 0 - #{dest.value}" }
      end_block
    end

    # 実数を整数へ写す。**0 方向へ切り捨てます**
    #
    # KV スクリプトの代入はそのまま切り捨てますが、**ST は四捨五入します**
    # (実機で確認済み: 3.7 が 4、-2.7 が -3 になりました)。丸めた向きを見て
    # 1 だけ戻します。`to_i` も `floor` も `round` もデバイスへの書き込みも
    # この切り捨てを当てにしているので、直すのはここ 1 箇所で足ります。
    def truncate_float_into(target, source, comment = nil)
      line "#{target} = #{source}#{comment ? "      ' #{comment}" : ''}"
      return unless dialect.rounds_float_to_int?

      note "この機種の実数→整数は四捨五入。0 方向へ 1 だけ戻す"
      if_else_block("#{source} >= 0") do
        if_("#{target} > #{source}") { line "#{target} = #{target} - 1" }
      end
      if_("#{target} < #{source}") { line "#{target} = #{target} + 1" }
      end_block
    end

    # 実数→整数。整数はそのまま
    #
    # 同じスロットを .F で読んで .L で書くため、一度スクラッチに移します。
    def to_i_into(dest)
      if_("#{dest.tag} = #{TT_FLOAT}") do
        note "0 方向へ切り捨て (Ruby の Float#to_i と同じ)"
        truncate_float_into(scratch32, dest.float)
        line "#{dest.value} = #{scratch32}"
        line "#{dest.tag} = #{TT_INTEGER}"
      end
    end

    # 整数→実数。実数はそのまま
    def to_f_into(dest)
      if_("#{dest.tag} = #{TT_INTEGER}") do
        note "整数→実数。同じスロットを .L で読んで .F で書くためスクラッチを挟む"
        line "#{scratch_float} = #{dest.value}"
        line "#{dest.float} = #{scratch_float}"
        line "#{dest.tag} = #{TT_FLOAT}"
      end
    end

    # 切り下げ。整数はそのまま
    def floor_into(dest)
      if_("#{dest.tag} = #{TT_FLOAT}") do
        note "KV の実数→整数は 0 方向へ切り捨て。負で端数があるときだけ 1 引く"
        truncate_float_into(scratch32, dest.float)
        if_("#{dest.float} < 0") do
          if_("#{scratch32} <> #{dest.float}") { line "#{scratch32} = #{scratch32} - 1" }
        end
        line "#{dest.value} = #{scratch32}"
        line "#{dest.tag} = #{TT_INTEGER}"
      end
    end

    # 四捨五入。整数はそのまま
    def round_into(dest)
      if_("#{dest.tag} = #{TT_FLOAT}") do
        note "Ruby の round は 0 から遠い方へ丸める (2.5→3, -2.5→-3)"
        if_else_block("#{dest.float} >= 0") { line "#{scratch_float} = #{dest.float} + 0.5" }
        line "#{scratch_float} = #{dest.float} - 0.5"
        end_block
        truncate_float_into(scratch32, scratch_float)
        line "#{dest.value} = #{scratch32}"
        line "#{dest.tag} = #{TT_INTEGER}"
      end
    end

    # スロットに true / false を書く
    def assign_bool(slot, value)
      tag = value ? TT_TRUE : TT_FALSE
      line "#{slot.value} = #{TT_CANONICAL_VALUE.fetch(tag)}"
      line "#{slot.tag} = #{tag}"
    end

    # GETGV/SETGV はデバイステーブルが Z3-Z8 を占有するため、
    # レジスタアドレスには副オペランド用の Z を使う
    def global_reg_slot(name)
      devices.reg_slot([:reg, name], operand(name), z: Z_SECONDARY)
    end

    # 値スロットの先頭アドレスを Z に設定し、タグと値の参照を返す
    # 同じスロットを同一命令内で複数回参照しても Z 設定は1度だけ出力する
    #
    # 型サフィックスはデバイス側に付ける (EM1.L:Z1)。
    # EM1:Z1.L と書くと .L がインデックスレジスタに結合し、
    # エラーにならないまま16ビットアクセスに退化する。

    def fetch_byte(target) = read_bytecode_into(target)

    # 16ビットビッグエンディアン (上位バイトが先)
    def fetch_u16(target)
      note "16bit big-endian: hi byte, lo byte"
      read_bytecode_into("Z3")
      read_bytecode_into("Z4")
      line "#{target} = Z3 * 256 + Z4"
    end

    # 24ビットビッグエンディアン (OP_ENTER の aspec)
    #
    # #{layout.device_name} は16ビットなので 1 ワードに収まりません。上位バイトを
    # そのオペランドに、下位 2 バイトを次のオペランドに分けて置きます。
    # 使う側 (enter_method) はこの分け方を前提にしています。
    def fetch_u24(target)
      note "24bit big-endian。16ビットに収まらないため上位バイトと下位2バイトに分ける"
      read_bytecode_into(target)
      read_bytecode_into("Z3")
      read_bytecode_into("Z4")
      line "#{operand(:b)} = Z3 * 256 + Z4   ' aspec の下位2バイト"
    end

    def chain_head(first, cond)
      line(first ? "IF #{cond} THEN" : "ELSE IF #{cond} THEN")
    end

    def word_device_body(mode, device, slot)
      branches = ACCESS_BRANCHES
      branches = branches.reject { |value, _| value == ACCESS_F } if device_set.no_float_types.include?(device.type)

      first = true
      branches.each do |value, _suffix|
        chain_head(first, "Z8 = #{value}")
        first = false
        indent
        word_access(mode, device, value, slot)
        dedent
      end
      line "ELSE"
      indent
      word_access(mode, device, ACCESS_S, slot)
      dedent
      line "END IF"
    end

    # 1つのアクセス幅に対する読み書き
    #
    # 読み取りは幅に応じた型タグも書く。書き込みはあらかじめ用意した
    # 整数・実数のスクラッチを使うため、レジスタの型を再び見なくてよい。
    #
    # **デバイスの指し方は機種によります** (tools/devices.rb)。KV は幅を
    # サフィックスで選ぶので 1 つの式で済みますが、三菱にその書き方が無く、
    # 32 ビットは 16 ビット 2 回に開きます。
    def word_access(mode, device, access, slot)
      float = access == ACCESS_F

      if mode == :read
        line "#{float ? slot.float : slot.value} = #{devices.device_read(device, access, Z_DEVICE)}"
        line "#{slot.tag} = #{float ? TT_FLOAT : TT_INTEGER}"
      else
        devices.device_write(device, access, Z_DEVICE, write_source(float))
      end
    end

    # 書き込む値の見え方
    #
    # **同じ場所を 3 通りで渡します。** KV は幅の付いた 1 つの式で書けますが、
    # 三菱は 32 ビットを 16 ビット 2 回に開くので、上位・下位が要ります。
    def write_source(float)
      base = float ? layout.temp32_b_addr : layout.temp32_addr
      scratch_source(base).tap { |s| s.value = scratch_float if float }
    end

    # スクラッチの中身を書き込む値として渡す
    def scratch_source(base = layout.temp32_addr)
      WriteSource.new(value: devices.state_long(base), long: devices.state_long(base),
                      lo: state(base), hi: state(base + 1))
    end

    # Z に載せたアドレスの 32 ビットを読む。**値の式を返します**
    #
    # **KV は 1 つの式ですが、三菱に 32 ビットの書き方がありません。** 16 ビット
    # 2 回に開いてスクラッチへ載せるので、どちらのスクラッチを使うかを
    # 指定します。2 つを同時に見比べるところ (ループの添字と上限) があります。
    def long_at(z, offset, secondary: false)
      devices.long_at(z, offset, secondary ? layout.temp32_b_addr : layout.temp32_addr)
    end

    # Z に載せたアドレスへ 32 ビットを書く
    def write_long_at(z, offset, source) = devices.write_long_at(z, offset, source)

    # 書き込み用に、レジスタの値を必要な形へ変換する
    #
    # 実数レジスタを .S へ書くときは数値変換 (0方向へ切り捨て) が要り、
    # 整数レジスタを .F へ書くときは逆の変換が要る。ここで1度だけ済ませて
    # おけば、アクセス幅ごとの分岐でレジスタの型を見なくてよくなる。
    #
    # 【重要】両方の形を先に作ってはいけない。Infinity や NaN を整数へ変換すると
    # 浮動小数点フォーマット異常になるため、.F へ書くだけの場合に整数への変換を
    # 実行すると `$DM100F = 1.0 / 0` が PLC のエラーになる。
    def prepare_write_scratches(slot)
      note "レジスタの値を書き込み先の幅に合わせて変換する"
      note "使う側の形だけを作る。Infinity や NaN の整数変換は"
      note "浮動小数点フォーマット異常になるため、.F 書き込みでは行わない"
      if_else_block("Z8 = #{ACCESS_F}") do
        if_else_block("#{slot.tag} = #{TT_FLOAT}") { line "#{scratch_float} = #{slot.float}" }
        line "#{scratch_float} = #{slot.value}      ' 整数→実数"
        end_block
      end
      if_else_block("#{slot.tag} = #{TT_FLOAT}") do
        truncate_float_into(scratch32, slot.float, "実数→整数 (0方向へ切り捨て)")
      end
      line "#{scratch32} = #{slot.value}"
      end_block
      end_block
    end

    def bit_device_body(mode, device, slot, error_code:, checked: false)
      bit = devices.bit_ref(device, Z_DEVICE)
      writable = device.writable
      if mode == :read
        if_else_block(bit) { assign_bool(slot, true) }
        assign_bool(slot, false)
        end_block
      elsif writable
        if_else_block("#{scratch32} <> 0") { line dialect.write_bit(bit, true) }
        line dialect.write_bit(bit, false)
        end_block
      elsif checked
        note "接点は書けない。呼ぶ側が個別ビットを弾いている。ここへは来ない"
      else
        note "接点は書けない。タイムアップ・カウントアップで決まる"
        vm_error(error_code)
      end
    end
  end

  # VM のスクリプトを生成する
  #
  # generate は { ファイル名 => 内容 } を返します。**1 本にまとめると
  # KV Studio の上限 (スクリプト 1 本あたり 264,144 文字、対のない
  # LABEL / CJ / GOTO が 200) に収まらないため、複数に分けます。**
  # 上限はスクリプトごとなので、分けた分だけ余裕が増えます。
  #
  # 2 つのループはラダーに置きます。**ラダーの FOR は回数しか指定できず、
  # 途中で抜けられません。**回数はスクリプトが決めてデバイスに置き、
  # 走らないインスタンスは 0 にして内側ごと飛ばします。
  #
  #   [前口上]                  Z 退避 / バンク選択 / 外側の回数
  #   FOR 外側 (インスタンス)
  #     [頭出し]                Z9 を進める / 内側の回数
  #     FOR 内側 (ステップ)
  #       [取り込み]            範囲検査 / fetch / PC 進め
  #       [群 1] … [群 n]       自分の担当番号だけ実行する
  #     NEXT
  #   NEXT
  #   [後始末]                  バンク復帰 / Z 復元
  class KvsGenerator
    include VmConstants

    # 生成物の親。**書き出し先は dialect.directory で決まります** (メーカー/機種)
    PLC_DIR = File.expand_path("../plc", __dir__)

    # ファイル名の通し番号
    #
    # **ラダーに置く順に並びます。**取り込むときに順番を間違えないよう、
    # 名前で並べ替えれば置く順になるようにしてあります。群の数を変えると
    # 番号がずれますが、生成しなくなった名前は `write!` が消します。
    #
    # `init` はリセットハンドラで、Z の退避もバンクの選択も自分で行う
    # 独立したスクリプトです。**本体より先に置きます。**後ろだと、要求の
    # あったスキャンで古い状態のまま命令が進んでしまいます。
    def self.file_name(index, stem, extension = "kvs")
      format("vm_%02d_%s.%s", index + 1, stem, extension)
    end

    # どの群の範囲にも入らない番号
    #
    # 走っていないときに取り込みがこれを置きます。**群のスクリプトは
    # ラダーの FOR の中で必ず呼ばれるため、実行してよいかどうかを
    # オペコード番号だけで判断できるようにしています。**
    UNREACHABLE_OPCODE = 65_535

    # **この機種で使う番号。** 三菱の INT は符号付きなので上限が違います
    def unreachable_opcode = dialect.word_sentinel

    attr_reader :layout

    attr_reader :dialect

    def initialize(opcodes = OpcodeTable.all, layout: MemoryLayout.default,
                   dialect: KvsDialect.new, features: Features.all)
      @layout = layout
      @dialect = dialect
      @features = features
      # **機種の段階と設定の機能、両方で絞ります。** 段階は方言が持つ
      # 「その機種に書いたところまで」、機能は設定で外したものです
      @opcodes = dialect.select_opcodes(opcodes)
                        .select { |op| features.opcode?(OpcodeTable::MRUBY_OPCODES[op.code]&.first) }
    end

    attr_reader :features

    # デコード対象のオペコードを保持するデバイス
    def opcode_var = query.opcode

    # 振り分けに使う写し。担当の群が実行したら空き番号で潰す
    def dispatch_var = query.state(layout.dispatch_addr)

    # 行を出さずにデバイス式だけを尋ねるための emitter
    def query = @query ||= KvsEmitter.new(layout: layout, dialect: dialect, features: features)

    # ラダーに置く順のファイル名 (番号付き)
    #
    # **リセットハンドラが先頭です。**本体より後ろに置くと、要求のあった
    # スキャンで古い状態のまま STEPS_PER_CYCLE 命令だけ進んでしまいます。
    # 書き出すファイルの役割
    #
    # **分けない機種は本体 1 本です** (tools/dialect.rb)。ステップのループも
    # 命令の振り分けもその中に入るので、ラダーは頭出しも群も知りません。
    def stems
      return %w[init body] unless dialect.splits_scripts?

      %w[init prologue instance fetch] +
        Array.new(dispatch_groups.size) { |i| "group#{i + 1}" } +
        %w[epilogue]
    end

    # 役割からファイル名を引く
    def file_name(stem) = self.class.file_name(stems.index(stem), stem, dialect.extension)

    def generate
      builders = { "body" => -> { build_body_source },
                   "prologue" => -> { build_prologue_source },
                   "instance" => -> { build_instance_source },
                   "fetch" => -> { build_fetch_source },
                   "epilogue" => -> { build_epilogue_source },
                   "init" => -> { build_init_source } }
      dispatch_groups.each_with_index do |group, i|
        builders["group#{i + 1}"] = -> { build_group_source(group, i) }
      end
      files = stems.to_h { |stem| [file_name(stem), dialect.finish(builders.fetch(stem).call, query.devices)] }

      # **付き物は本体を組み立てた後です。** 三菱のラベル一覧は生成コードが
      # 指したものを集めたものなので、指し終わるまで揃いません。
      files.merge(dialect.companion_files(query.devices))
    end

    # ラダーに並べる順のスクリプト名 (リセットハンドラを除く)
    def script_names = stems.reject { |stem| stem == "init" }.map { |stem| file_name(stem) }

    # 実行に関わるスクリプトを並び順につないだもの
    #
    # 生成結果を通しで検査するために使います。**ラダーはこの順に呼びます**が、
    # つないだものがそのまま動くわけではありません (ループはラダー側)。
    def source
      files = generate
      script_names.map { |name| files.fetch(name) }.join("\n")
    end

    def init_source
      generate.fetch(file_name("init"))
    end

    # 生成結果をファイルに書き出す。書き換わったファイル名を返す
    #
    # **生成しなくなったファイルは消します。**群の数を変えると余りが出ますが、
    # 残っていると KV Studio に古い中身を取り込むことになります。
    # 既定の書き出し先 (KV Studio のプロジェクトと同じ場所)
    def output_dir = File.join(PLC_DIR, dialect.directory)

    # **CSV は UTF-16LE です。** GX Works3 が書き出す形に合わせます
    def encoded(name, content)
      return content.b unless name.end_with?(".csv")

      ("\uFEFF" + content).encode("utf-16le").b
    end

    def write!(dir = output_dir)
      files = generate
      written = files.filter_map do |name, content|
        path = File.join(dir, name)
        bytes = encoded(name, content)
        next if File.exist?(path) && File.binread(path) == bytes

        File.binwrite(path, bytes)
        name
      end
      pattern = File.join(dir, "vm_*.#{dialect.extension}")
      removed = Dir[pattern].reject { |p| files.key?(File.basename(p)) }
      removed.each { |path| File.delete(path) }
      written + removed.map { |path| "#{File.basename(path)} (削除)" }
    end

    private

    # リセットハンドラ (毎スキャン実行、RESET_REQ = 1 のインスタンスだけ動く)
    def build_init_source
      e = KvsEmitter.new(layout: layout, dialect: dialect, features: features)
      z = KvsEmitter::Z_PRIMARY

      e.note "======================================="
      e.note "faRuby VM - Reset Handler"
      e.note "======================================="
      e.note "【自動生成】このファイルを直接編集しないでください。"
      e.note "  生成: tools/kvs_generator.rb  (rake vm_core)"
      e.note ""
      e.note "毎スキャン実行。RESET_REQ = 1 のインスタンスについて"
      e.note "VM 状態とレジスタファイルを初期化します。"
      e.note ""
      e.note "**電源投入後の最初のスキャンでも初期化します。** 詳しくは"
      e.note "emit_restart_on_power_up を見てください。"
      e.blank

      e.save_z_registers
      e.blank

      e.each_instance do
        e.blank
        emit_restart_on_power_up(e, z)
        e.line "IF #{e.state(layout.reset_req_addr)} = 1 THEN"
        e.blank
        e.indent
        emit_vm_state_reset(e, z)
        e.blank
        e.line "#{e.state(layout.reset_req_addr)} = 0     ' リセット要求クリア"
        e.dedent
        e.blank
        e.line "END IF"
        e.blank
      end

      e.blank
      e.restore_z_registers
      "#{e.lines.join("\n")}\n"
    end

    # VM 状態を初期化する。**止めた状態まで戻します**
    #
    # リセット要求と電源投入の両方から呼ばれます。書くのは実行の位置と
    # 値を置く場所で、**メソッド表は残します** — `load` のときに作るもので、
    # 消すとメソッド呼び出しが壊れます。バイトコードも固定領域なので残ります。
    def emit_vm_state_reset(e, z)
      e.line "#{e.pc} = 0      ' PC = 0"
      e.line "#{e.status} = #{VM_STOPPED}      ' STATUS = stopped"
      e.line "#{e.error} = 0      ' ERROR = none"
      e.line "#{e.state_long(layout.step_count_addr)} = 0    ' STEP_COUNT = 0"
      e.blank
      e.reset_to_top_irep
      e.blank
      e.clear_register_file(z)
      e.blank
      e.set_top_level_self
      e.blank
      e.clear_general_globals(z)
    end

    # 電源投入後の最初のスキャンで、走っていたものを先頭から走らせ直す
    #
    # **継続実行は危ないので選びません。** STATUS も PC も EM / D に残るため、
    # 何もしないと中断地点から続きが走ります。ところが取り込みは命令の実行前に
    # PC を進めるので、命令の途中で電源が切れるとオペランドを命令コードとして
    # 解釈します。設備の状態とプログラムの位置もずれます。
    #
    # **走らせ直すかどうかは電源が切れたときの状態で決めます。** 実行中だった
    # なら先頭から、停止・完了・エラーならそのまま止めておきます。設定を足して
    # いないのは、これが利用者の意図とふつう一致するからです。
    #
    # リセット要求に乗せず初期化をここでもう一度書くのは、下の枝が STATUS を
    # 停止にするためです。要求に乗せると「初期化のあと実行中へ戻す」ことを
    # 覚えておく場所が要り、VM 状態に 1 語足すことになります。
    def emit_restart_on_power_up(e, z)
      pulse = dialect.first_scan_pulse
      return if pulse.nil?

      e.note "=== 電源投入後の最初のスキャン ==="
      e.note "**実行中のまま切れていたら先頭から走らせ直す。** 継続はしない"
      e.if_(e.first_scan(pulse)) do
        e.if_("#{e.status} = #{VM_RUNNING}") do
          emit_vm_state_reset(e, z)
          e.blank
          e.line "#{e.status} = #{VM_RUNNING}      ' STATUS = running (先頭から)"
        end
        e.note "電源が切れる前のリセット要求は意味を失っている。"
        e.note "**残すと走らせ直した直後に止めてしまう**"
        e.line "#{e.state(layout.reset_req_addr)} = 0"
      end
      e.blank
    end

    # 経過時間を進める
    #
    # **1 スキャンに 1 回だけ走る場所に置きます。** 分ける機種は前口上、
    # 1 本にまとめる機種は本体の頭で、どちらもステップのループの外です。
    # ループの中に置くと 1 スキャンで何度も数えてしまいます。
    #
    # **立ち上がりだけを数えます。** 上がっている間ずっと足すと、スキャン
    # タイムによって足す回数が変わり、時間になりません。前回の状態を覚えて
    # おき、0 から 1 に変わったときだけ周期ぶんのミリ秒を足します。
    #
    # **止まっているインスタンスがあっても進みます。** 時間は VM の実行とは
    # 別物で、`run` していない間も経つためです。
    def emit_tick_update(e)
      pulses = dialect.clock_pulses
      return if pulses.empty?

      tick_ms = dialect.tick_ms
      e.note "=== 経過時間とクロックパルス ==="
      e.note "パルスを値スロットに写すので、Ruby からは真偽値として読める"
      e.note "**#{dialect.tick_pulse} だけは立ち上がりも数え、#{tick_ms}ms ずつ足す**"
      e.note "**スキャンタイムが周期の半分を超えると取りこぼす**"
      pulses.each do |period, device|
        bit = e.tick_pulse(device, period)
        e.if_else_block(bit) do
          if period == tick_ms
            e.if_("#{e.tick_prev} = 0") do
              e.line "#{e.ticks} = #{e.ticks} + #{tick_ms}"
            end
            e.line "#{e.tick_prev} = 1"
          end
          e.line "#{e.clock_value(period)} = #{TT_CANONICAL_VALUE.fetch(TT_TRUE)}"
          e.line "#{e.clock_tag(period)} = #{TT_TRUE}"
        end
        e.line "#{e.tick_prev} = 0" if period == tick_ms
        e.line "#{e.clock_value(period)} = #{TT_CANONICAL_VALUE.fetch(TT_FALSE)}"
        e.line "#{e.clock_tag(period)} = #{TT_FALSE}"
        e.end_block
      end
      e.blank
    end

    # [前口上] ラダーの外側 FOR の前に 1 回だけ動く
    def build_prologue_source
      e = KvsEmitter.new(layout: layout, dialect: dialect, features: features)
      emit_header(e)
      e.blank
      e.save_z_registers
      e.blank
      emit_tick_update(e)
      e.note "外側 (インスタンス) の回数をラダーへ渡す"
      e.line "#{layout.device(layout.ladder_instances_addr)} = #{layout.instances}"
      e.blank
      e.note "頭出しが最初に足すので、1 つ手前から始める"
      e.line "Z#{KvsEmitter::Z_INSTANCE} = #{layout.base - layout.instance_size}"
      finish(e)
    end

    # [本体] 1 本にまとめた VM。ラダーは 1 スキャンに 1 回呼ぶだけ
    #
    # **ステップのループがこの中にあります。** 分ける機種はラダーの FOR に
    # 出していますが、それだと途中で抜けられず、命令を打ち切る `BREAK` の
    # 相手も失います。ここでは `BREAK` がそのままステップのループを抜けます。
    #
    # **インスタンスは 1 つです。** VM 状態を型付きラベルで指すので、
    # 先頭をずらして使い回すことができません (tools/devices.rb)。
    def build_body_source
      e = KvsEmitter.new(layout: layout, dialect: dialect, features: features)
      emit_header(e)
      e.blank
      e.save_z_registers
      e.blank
      e.note "ブロックの先頭を Z#{KvsEmitter::Z_INSTANCE} に載せる"
      e.line "Z#{KvsEmitter::Z_INSTANCE} = #{layout.base}"
      e.blank
      emit_tick_update(e)
      e.note "1 スキャンぶんのステップ。**#{"BREAK"} はこのループを抜ける**"
      e.line "FOR #{e.state(layout.loop_counter_addr)} = 1 TO " \
             "#{e.state(layout.steps_per_cycle_addr)}"
      e.indent
      e.blank
      e.note "止まっていたら残りは回らない"
      e.if_("#{e.status} <> #{VM_RUNNING}") { e.line "BREAK" }
      e.blank
      emit_fetch(e)
      e.blank
      emit_dispatch(e)
      e.blank
      emit_range_check(e)
      e.dedent
      e.line "NEXT"
      e.blank
      e.restore_z_registers
      finish(e)
    end

    # [頭出し] 外側 FOR の中、内側 FOR の前
    def build_instance_source
      e = KvsEmitter.new(layout: layout, dialect: dialect, features: features)
      emit_box_header(e, "インスタンスの頭出し", "外側 FOR の中、内側 FOR の前")
      e.blank
      e.note "次のインスタンスのブロック先頭を Z#{KvsEmitter::Z_INSTANCE} に載せる"
      e.line "Z#{KvsEmitter::Z_INSTANCE} = Z#{KvsEmitter::Z_INSTANCE} + #{layout.instance_size}"
      e.blank
      e.note "内側 (ステップ) の回数をラダーへ渡す"
      e.note "**走らないインスタンスは 0 にして内側のループごと飛ばす。**"
      e.note "ラダーの FOR は途中で抜けられないため、ここで決めるしかない"
      steps = layout.device(layout.ladder_steps_addr)
      e.line "IF #{e.status} = #{VM_RUNNING} THEN"
      e.indent
      e.line "#{steps} = #{e.state(layout.steps_per_cycle_addr)}"
      e.dedent
      e.line "ELSE"
      e.indent
      e.line "#{steps} = 0"
      e.dedent
      e.line "END IF"
      finish(e)
    end

    # [取り込み] 内側 FOR の中、群のスクリプトの前
    def build_fetch_source
      e = KvsEmitter.new(layout: layout, dialect: dialect, features: features)
      emit_box_header(e, "命令の取り込み", "内側 FOR の中、群のスクリプトの前")
      e.blank
      e.note "**止まっていたら、どの群の範囲にも入らない番号を置く。**"
      e.note "ラダーの FOR は途中で抜けられないので、残りのステップは"
      e.note "群のスクリプトが範囲判定で素通りすることで空回りにする"
      e.line "IF #{e.status} <> #{VM_RUNNING} THEN"
      e.indent
      e.line "#{dispatch_var} = #{unreachable_opcode}"
      e.dedent
      e.line "ELSE"
      e.indent
      emit_fetch(e)
      e.dedent
      e.line "END IF"
      finish(e)
    end

    # [群 n] 内側 FOR の中。自分の担当番号だけ実行する
    def build_group_source(group, index)
      e = KvsEmitter.new(layout: layout, dialect: dialect, features: features)
      range = group_range(index)
      emit_box_header(e, format("オペコード 0x%02X - 0x%02X", range.first, range.last),
                      "内側 FOR の中 (#{index + 1} 番目の群)")
      e.blank
      e.note "担当外の番号はここで素通りする。**判定はループの外に置く。**"
      e.note "見るのは上限だけ。#{range.first} 未満は手前の群が実行して"
      e.note "#{unreachable_opcode} で潰しているので、ここには届かない"
      e.line "IF #{dispatch_var} <= #{range.last} THEN"
      e.indent
      e.blank
      e.note "後ろの群がもう一度実行しないように潰す。**本体より先に置く。**"
      e.note "本体は途中で BREAK することがあり、後ろに置くと通らない"
      e.line "#{dispatch_var} = #{unreachable_opcode}"
      e.blank
      emit_break_frame(e) do
        emit_opcode_chain(e, group)
        e.blank
        emit_range_check(e)
      end
      e.dedent
      e.line "END IF"
      finish(e)
    end

    # [後始末] ラダーの外側 FOR の後に 1 回だけ動く
    def build_epilogue_source
      e = KvsEmitter.new(layout: layout, dialect: dialect, features: features)
      emit_box_header(e, "後始末", "外側 FOR の後")
      e.blank
      e.restore_z_registers
      finish(e)
    end

    # BREAK の相手になる空回りのループ
    #
    # **BREAK はスクリプトの中で FOR と対になっていなければなりません。**
    # ステップのループはラダーへ出したので、命令の途中で処理を打ち切る
    # BREAK は相手を失います。1 回だけ回るループで包み、抜けたら
    # スクリプトが終わるようにします。
    #
    # 打ち切る側はどれも直前に STATUS を実行中以外にしています。次の
    # ステップでは取り込みが範囲外の番号を置くので、残りは空回りになります。
    def emit_break_frame(e)
      e.note "BREAK の相手 (1 回だけ回る)。抜けるとこのスクリプトが終わる"
      e.line "FOR #{e.state(layout.loop_counter_addr)} = 1 TO 1"
      e.indent
      e.blank
      yield
      e.dedent
      e.line "NEXT"
    end

    def finish(e) = "#{e.lines.join("\n")}\n"

    # 前口上以外のスクリプトの見出し
    #
    # オフセットの一覧やデバイスの使い方は前口上にまとめてあります。
    # ここには置き場所と役割だけを書きます。
    def emit_box_header(e, title, place)
      e.note "======================================="
      e.note "faRuby VM - #{title}"
      e.note "======================================="
      e.note "【自動生成】このファイルを直接編集しないでください。"
      e.note "  定義: tools/opcode_table.rb"
      e.note "  生成: tools/kvs_generator.rb  (rake vm_core)"
      e.note "  編集した場合 test_kvs_generator.rb が失敗します。"
      e.note ""
      e.note "ラダーでの置き場所: #{place}"
      e.note "並び順と役割は #{file_name('prologue')} の先頭にあります。"
    end

    # ラダーへの並べ方
    #
    # **分ける機種はラダーが順に呼び、回数も持ちます。** まとめる機種は
    # 1 回呼ぶだけで、ステップのループは本体の中にあります。
    def emit_placement(e)
      unless dialect.splits_scripts?
        e.note "【ラダーへの置き方】1 スキャンに 1 回呼ぶだけです"
        e.note "  #{file_name('init')}   リセットハンドラ (本体より先)"
        e.note "  #{file_name('body')}   ← このファイル"
        e.note ""
        e.note "**ステップのループはこの中にあります。** ラダーの FOR は回数しか"
        e.note "指定できず途中で抜けられませんが、ST の FOR は抜けられます。"
        e.note "命令を打ち切る BREAK もそのままステップのループを抜けます。"
        return
      end

      e.note "【ラダーに並べる順】ファイル名の番号が置く順です"
      e.note "  #{file_name('init')}       リセットハンドラ (本体より先)"
      e.note "  #{file_name('prologue')}   ← このファイル"
      e.note "  FOR #{layout.device(layout.ladder_instances_addr)} 回          " \
             "(外側 / インスタンス)"
      e.note "    #{file_name('instance')}"
      e.note "    FOR #{layout.device(layout.ladder_steps_addr)} 回        " \
             "(内側 / ステップ)"
      e.note "      #{file_name('fetch')}"
      dispatch_groups.each_index { |i| e.note "      #{file_name("group#{i + 1}")}" }
      e.note "    NEXT"
      e.note "  NEXT"
      e.note "  #{file_name('epilogue')}"
      e.note ""
      e.note "**ラダーの FOR は回数しか指定できず、途中で抜けられません。**"
      e.note "回数はスクリプトが決めて上の 2 つのデバイスに置きます。"
      e.note "走らないインスタンスは 0、止まった後のステップは空回りです。"
      e.note ""
      e.note "1 本にまとめないのは KV Studio の上限のためです。"
      e.note "  スクリプト 1 本あたり 264,144 文字"
      e.note "  対のない LABEL / CJ / GOTO が 200"
      e.note "**どちらもスクリプトごとに数えるため、分けた分だけ余裕が増えます。**"
    end

    def emit_header(e)
      e.note "======================================="
      e.note "faRuby VM#{dialect.splits_scripts? ? " - 前口上 (ラダーの外側 FOR の前)" : ""}"
      e.note "======================================="
      e.note "【自動生成】このファイルを直接編集しないでください。"
      e.note "  定義: tools/opcode_table.rb"
      e.note "  生成: tools/kvs_generator.rb  (rake vm_core)"
      e.note "  編集した場合 test_kvs_generator.rb が失敗します。"
      e.note ""
      emit_placement(e)
      e.note ""
      e.note "#{layout.device_name} デバイスを使用。"
      e.note ""
      e.note "インスタンスごとに #{layout.instance_size} ワードのブロックを使います。"
      layout.instances.times do |i|
        block = layout.for_instance(i)
        e.note "  インスタンス#{i}  #{layout.device(block.origin)}-#{layout.device(block.block_last_addr)}"
      end
      e.note ""
      e.note "実行中のブロック先頭は Z#{KvsEmitter::Z_INSTANCE} に載っています。"
      e.note "ブロック内の位置はオフセットをインデックス修飾で足して指します。"
      e.note "どのインスタンスでも同じコードが動くのはこのためです。"
      e.note ""
      e.note "ブロック先頭からのオフセット:"
      e.note "  #{e.pc}#{' ' * 2}= PC (プログラムカウンタ)"
      e.note "  #{e.status}  = STATUS (0=停止, 1=実行中, 2=完了, 3=エラー)"
      e.note "  #{e.error}  = ERROR"
      e.note "  #{e.state(layout.steps_per_cycle_addr)}  = STEPS_PER_CYCLE"
      e.note "  #{e.opcode}  = CURRENT_OPCODE (デバッグ用)"
      e.note "  #{e.operand(:a)}  = operand a"
      e.note "  #{e.operand(:b)}  = operand b"
      e.note "  #{e.operand(:c)}  = operand c"
      e.note "  #{e.state(layout.reset_req_addr)} = RESET_REQ (1=リセット要求, vm_init で処理)"
      e.note "  #{e.scratch_lo} = 32ビット合成スクラッチ 下位ワード"
      e.note "  #{e.scratch_hi} = 32ビット合成スクラッチ 上位ワード"
      e.note "         #{layout.device_name} は無サフィックスだと16ビット符号なしのため、負値や"
      e.note "         65535 超の即値は一旦この2ワードに置いてから .L で読む"
      e.note "  #{e.state(layout.reg_base_addr)} = REG_BASE (レジスタ窓の先頭。呼び出しでずれる)"
      e.note "  #{e.state(layout.cur_bytecode_addr)} = 実行中の irep のバイトコード先頭"
      e.note "  #{e.state(layout.cur_pool_addr)} = 実行中の irep の定数プール先頭"
      e.note "  #{e.state(layout.cur_symbols_addr)} = 実行中の irep のシンボル表先頭"
      e.note "  #{e.state(layout.array_sp_addr)} = ARRAY_SP (次に渡す配列スロット。返さないので減らない)"
      e.note "  +#{layout.offset_of(layout.reg_file_base)}~ = レジスタスタック (値スロット #{SLOT_WORDS}ワード/レジスタ)"
      e.note "  +#{layout.offset_of(layout.frame_stack_base)}~ = 呼び出しスタック " \
             "(#{MemoryLayout::FRAME_WORDS}ワード/段)"
      e.note "  +#{layout.offset_of(layout.method_table_base)}~ = メソッド表 " \
             "(クラス #{layout.max_classes} × 名前 #{layout.max_methods})"
      e.note "  +#{layout.offset_of(layout.general_global_base)}~ = 汎用グローバル変数 " \
             "(値スロット #{SLOT_WORDS}ワード/変数)"
      e.note "  +#{layout.offset_of(layout.array_pool_base)}~ = 配列プール " \
             "(#{layout.array_slot_words}ワード/スロット: 要素数 + 予備 + 要素#{layout.max_array_len}個)"
      e.note "         見出しの +#{MemoryLayout::SLOT_MARK} が回収の印 " \
             "(0 = 未到達、それ以外は到達したときの型タグ)"
      e.note "  +#{layout.offset_of(layout.gc_work_base)}~ = GC 作業領域 " \
             "(#{MemoryLayout::GC_WORK_WORDS}ワード。空き表を使い切ったときだけ走る)"
      e.note "         +#{MemoryLayout::GC_CURSOR} が空き表のしおり " \
             "(#{layout.max_arrays} 以上 = 空き表は空)"
      e.note ""
      e.note "実行中に変わらないものは #{layout.fixed_device_name} のバンク " \
             "#{layout.fixed_bank} (#{layout.fixed_device(0)} から) に置く。"
      e.note "**基点をリテラルで書いて相対で指すので、バンクの切り替えは要らない。**"
      e.note "ホストも同じアドレスで書くため食い違わない (memory.fixed_bank)。"
      e.note "インスタンス#{layout.instance_index}のブロックは " \
             "#{layout.fixed_device(layout.fixed_origin)}-" \
             "#{layout.fixed_device(layout.fixed_origin + layout.fixed_instance_size - 1)}:"
      e.note "  #{layout.fixed_device(layout.irep_table_base)}~ = IREPテーブル " \
             "(#{MemoryLayout::IREP_TABLE_STRIDE}ワード/irep)"
      e.note "  #{layout.fixed_device(layout.bytecode_base)}~ = バイトコード (1バイト/1ワード)"
      e.note "  #{layout.fixed_device(layout.pool_base)}~ = 定数プール (値スロット #{SLOT_WORDS}ワード/エントリ)"
      e.note "  #{layout.fixed_device(layout.device_table_base)}~ = シンボル表 " \
             "(#{DEVICE_TABLE_STRIDE}ワード/エントリ)"
      e.note ""
      e.note "バイトコード・定数プール・シンボル表は全 irep で 1 つの領域を分け合う。"
      e.note "irep ごとの位置は IREP テーブルにあり、切り替え時に VM 状態へ写す。"
      e.note "そのため上のアドレスは領域の先頭であって、実行中の位置ではない。"
      e.note "**インスタンスごとに位置が違うため、EM#{layout.offset_of(layout.irep_table_addr_addr)}:Z9 " \
             "から引く。**"
      e.note ""
      e.note "Z#{KvsEmitter::USED_Z.first}-Z#{KvsEmitter::USED_Z.last} を使用 " \
             "(Z11/Z12 は特別な用途があり使用不可、Z10 は未使用)"
      e.note "  Z はラダーと共有する資源のため、スクリプトの先頭で退避し末尾で復元する。"
      e.note "  faRuby の実行前後で Z の内容は変わらない。"
      e.note "  退避先 #{layout.device(layout.z_save_addr(KvsEmitter::USED_Z.first))}-" \
             "#{layout.device(layout.z_save_addr(KvsEmitter::USED_Z.last))} " \
             "(インスタンスループの外なので絶対アドレス)"
      e.note ""
      e.note "【重要】インデックス修飾と型サフィックスの順序"
      e.note "  正: EM0.L:Z1   デバイスに .L が付く → 32ビットアクセス"
      e.note "  誤: EM0:Z1.L   .L がインデックスレジスタ Z1 に結合してしまい、"
      e.note "                 エラーにならないまま16ビットアクセスになる"
      e.note "  インデックスの刻み幅は .L でも 1 ワード。下位ワードが先。"
    end

    def emit_fetch(e)
      e.note "=== FETCH OPCODE ==="
      e.read_bytecode_into(e.opcode)
      e.prepare_instruction
      e.count_step
      emit_prologues(e)
      return unless dialect.splits_scripts?

      e.blank
      e.note "振り分け用の写し。担当の群が実行したら空き番号で潰す"
      e.line "#{dispatch_var} = #{e.opcode}"
      e.blank
      e.note "どの群の担当でもない番号。群の中の抜けはそれぞれの群が見る"
      e.if_("#{e.opcode} > #{max_opcode}") do
        e.line "#{e.status} = #{VM_ERROR}"
        e.line "#{e.error} = #{e.opcode}"
        e.line "#{dispatch_var} = #{unreachable_opcode}"
      end
    end

    # 前処理だけの命令。**枝を持たず、別の命令の枝へ落ちます**
    #
    # mruby の vm.c と同じ形です (`OP_SSEND` は self をレシーバ位置に置いてから
    # `OP_SEND` へ)。別々に書いていたころは組み込みメソッドの振り分けが生成
    # コードに 2 度展開され、KV 全体の 14% を占めていました。
    #
    # **オペランドはまだ読めません。** 枝の中で読み直すので、ここでは覗くだけで
    # PC を進めません。
    def emit_prologues(e)
      @opcodes.reject(&:branch?).each do |op|
        # **前処理ごとに Z に覚えたアドレスを捨てます。** 1 つ目が組み立てたスロットの
        # アドレスを 2 つ目が使い回すと、組み立てる行が出ないまま参照だけが
        # 残ります。前処理は互いに素通りするので、持ち越してはいけません
        # (実機で起きました。`OP_SSENDB` が self を写さないまま落ちました)
        e.begin_instruction
        e.blank
        e.note "#{op.name}: #{op.summary}"
        e.if_("#{e.opcode} = #{op.code}") do
          # **中身を書かない前処理もあります** (`OP_GETIV` は落とすだけ)。
          # オペランドを覗くのは中身がそれを使うときだけです
          if op.body
            e.note "オペランド a を覗く。枝の中で読み直すので PC は進めない"
            e.peek_bytecode_into(e.operand(:a))
            op.body.call(e)
          end
          e.line "#{e.opcode} = #{op.enters}"
        end
      end
    end

    # 命令の振り分け。**組を入れ子にします**
    #
    # 1 本の長い連なりにすると、後ろの命令ほど手前の枝を全部通ることになり
    # ます。組で 1 度ふるっておけば、担当外の組は比較 1 回で飛ばせます。
    # **分ける機種と同じ形を、スクリプトを分けずに作っています。**
    #
    # 実行済みの目印 (振り分け用の写し) は要りません。連なりが 1 本なので、
    # 当たった枝だけが通ります。
    def emit_dispatch(e)
      dispatch_groups.each_with_index do |group, index|
        range = group_range(index)
        e.line(index.zero? ? "IF #{opcode_var} <= #{range.last} THEN" \
                           : "ELSE IF #{opcode_var} <= #{range.last} THEN")
        e.indent
        e.note format("オペコード 0x%02X - 0x%02X", range.first, range.last)
        emit_opcode_chain(e, group)
        e.dedent
      end
      e.line "ELSE"
      e.indent
      e.note "どの組の担当でもない番号"
      e.line "#{e.status} = #{VM_ERROR}"
      e.line "#{e.error} = #{e.opcode}"
      e.line "BREAK"
      e.dedent
      e.line "END IF"
    end

    # 命令の振り分けを何組に分けるか
    #
    # **KV Studio は「対のない LABEL / CJ / GOTO」を 200 までしか許しません。**
    # `IF` / `ELSE IF` はラダーの条件ジャンプになり、連なりの各枝は連なりの
    # 終わりへ飛ぶので `END IF` が出るまで対になりません。**1 本の連なりに
    # 枝を並べるほど溜まります。**
    #
    # 番号の範囲で組に分け、**組ごとに別のスクリプトにします。**溜まりは
    # 組の中の枝の数だけで済み、文字数の上限もスクリプトごとに別々に
    # 数えられます。組を増やしても両方の上限から遠ざかります。
    #
    # 速度にも効きます。1 本に並べていたときは後ろの命令ほど手前の枝を
    # 全部通っていましたが、担当外の組は比較 1-2 回で終わります。
    # **手前にある比較の数だけが効く**というこれまでの測定と合います。
    #
    # 振り分けをラダーに置かないのは、置くと組の切り方を変えるたびに
    # ラダーを描き直すことになるためです。**ラダーは組の数だけスクリプトを
    # 順に呼ぶだけで、境界を知りません。**
    DISPATCH_GROUPS = 8

    # 番号の範囲で分けた組。1 組が 1 スクリプトになる
    def dispatch_groups
      @dispatch_groups ||= @opcodes.each_slice((@opcodes.size.to_f / DISPATCH_GROUPS).ceil).to_a
    end

    # 組が担当する番号の範囲
    #
    # **下限は前の組の続きにします。**実装していない番号が組と組の間に
    # 落ちると、どのスクリプトも拾わずに素通りしてしまうためです。
    # 1 本の連なりだったころは次の組の `ELSE` が拾っていました。
    def group_range(index)
      groups = dispatch_groups
      low = index.zero? ? 0 : groups[index - 1].last.code + 1
      low..groups[index].last.code
    end

    # 実装しているオペコードの最大番号
    def max_opcode = @opcodes.map(&:code).max

    # 組の中の連なり。当たらなければ未知のオペコード
    def emit_opcode_chain(e, group)
      group.select(&:branch?).each_with_index do |op, i|
        e.line(i.zero? ? "IF #{opcode_var} = #{op.code} THEN" : "ELSE IF #{opcode_var} = #{op.code} THEN")
        e.indent
        e.begin_instruction
        e.note op.header_comment
        e.fetch_operands(op.operand_sizes)
        op.body&.call(e)
        e.dedent
        e.blank
      end

      e.line "ELSE"
      e.indent
      e.note "未知のオペコード: エラー"
      e.line "#{e.status} = #{VM_ERROR}"
      e.line "#{e.error} = #{e.opcode}"
      e.line "BREAK"
      e.dedent
      e.blank
      e.line "END IF"
    end

    def emit_range_check(e)
      e.note "バイトコード範囲チェック"
      e.if_("#{e.pc} >= #{e.state(layout.bytecode_len_addr)}") do
        e.line "#{e.status} = #{VM_FINISHED}"
        e.line "BREAK"
      end
      e.blank
    end
  end
end

if __FILE__ == $0
  puts FaRuby::KvsGenerator.new.source
end
