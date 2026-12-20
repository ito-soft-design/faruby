# frozen_string_literal: true

# デバイスの指し方
#
# **命令の意味と算法は機種によらず同じで、違うのはデバイスをどう指すかです。**
# 生成器 (KvsEmitter) は 2,600 行ありますが、そのほとんどは型の区分・エラー
# コード・文字列の扱いといった算法で、機種を増やしても変わりません。変わるのは
# ここに集めた十数個です。
#
# 三菱版をバックエンドごと別に書く道もありましたが、**算法をもう一組持つ**
# ことになります。`OP_SSEND` が `OP_SEND` の振り分けを重複して持っているせいで
# 起きた問題と同じものを、自分から作ることになるため採りませんでした。
#
# ## 機種による違い
#
#   KV      Z1 = EM7:Z9 * 4 + EM32:Z9 + Z9      アドレスを Z に組み立てて
#           EM1.L:Z1 = EM1.L:Z2                 修飾で指す
#
#   MELSEC  VMRV[VMOPA] := VMRV[VMOPB];         型付きラベル配列の添字
#
# KV は 1 本の Z でタグと値の両方を指し、MELSEC は配列を型ごとに分けます。
# **アドレス計算そのものが要らなくなる**ので、文の書き替えでは届きません。

require_relative "memory_layout"
require_relative "vm_constants"

module FaRuby
  # 生成コードを組み立てられない
  class GeneratorError < StandardError; end

  # インデックスレジスタの退避・復元
  #
  # **Z はラダーと共有する資源です。** faRuby が作業用に書き換えるので、
  # 実行の前後で内容が変わらないようにします (1 スキャンにつき 1 回)。
  # 退避先の指し方だけが機種で違い、手順は同じです。
  module SavesIndexRegisters
    # faRuby が書き換える Z レジスタ
    #
    # KV では Z11 / Z12 に特別な用途があり使用できません (実機で確認済み)。
    # 使えるのは Z1-Z10 で、faRuby は Z1-Z9 を使います。
    USED_Z = (1..9).to_a.freeze

    def save_index_registers
      @emitter.note "インデックスレジスタの退避"
      @emitter.note "Z はラダーと共有する資源のため、faRuby の実行前後で"
      @emitter.note "内容が変わらないようにする (1スキャンにつき1回)"
      USED_Z.each { |z| @emitter.line "#{z_save(z)} = Z#{z}" }
    end

    def restore_index_registers
      @emitter.note "インデックスレジスタの復元"
      USED_Z.each { |z| @emitter.line "Z#{z} = #{z_save(z)}" }
    end
  end

  # KV スクリプト / ST (KV-5000・KV-X500) のデバイスの指し方
  #
  # ブロック先頭は Z9 に載っています。ブロック内の固定位置はオフセットを
  # インデックス修飾で足して指します (`EM7:Z9`)。こうすることで、どの
  # インスタンスでも同じコードが動きます。
  #
  # **型サフィックスはデバイス側に付けます** (`EM16.L:Z9`)。`EM16:Z9.L` と
  # 書くと `.L` がインデックスレジスタに結合し、エラーにならないまま
  # 16 ビットアクセスに退化します (実機で 91 箇所やりました)。
  class KvDevices
    include VmConstants

    # アクセス幅とデバイスに付けるサフィックス
    #
    # **KV は幅をデバイス側に付けて選びます** (`DM0.L:Z6`)。三菱にこの書き方は
    # 無いので、この対応表も KV だけのものです。
    ACCESS_SUFFIX = { ACCESS_S => "S", ACCESS_U => "U", ACCESS_L => "L",
                      ACCESS_D => "D", ACCESS_F => "F" }.freeze

    include SavesIndexRegisters

    # インデックスレジスタの割り当て
    # Z1 = 主オペランド (通常は代入先の R[a])、Z2 = 副オペランド
    # Z3-Z8 はバイトコードフェッチとデバイステーブル参照が使う
    # Z9 = 実行中インスタンスのブロック先頭
    Z_PRIMARY = 1
    Z_SECONDARY = 2
    Z_INSTANCE = 9
    # OP_SETIDX の代入元。Z1 は参照、Z2 は添字が使うので3本目を割り当てる
    Z_VALUE = 3


    # 値スロットへの参照
    #
    # **呼ぶ側が使うのは「タグ」「値」「実数として」の 3 つだけです。**
    # どう指すかは機種が決めます。KV は 1 本の Z から、MELSEC は構造体の
    # 添字から作ります。
    #
    # 値は 32ビット整数としても単精度実数としても読めます。どちらで読むかは
    # 実行時のタグで決まるため、生成コードは両方を出しておいて IF で選びます。
    Slot = Struct.new(:tag, :value, :float, :word_ref) do
      # 値ワードを16ビット単位で指す (IEEE754 のビット列を直接書くときに使う)
      def word(offset) = word_ref.call(offset)
    end

    attr_reader :layout

    # emitter: 行を出す相手。**アドレスを Z に載せる行が要る**ため持ちます。
    # MELSEC は添字で直接指すので、その実装では行が出ません。
    def initialize(layout, emitter = nil)
      @layout = layout
      @emitter = emitter
      @slot_cache = {}
    end

    # --- インデックス修飾の基点 ---

    # 例: "EM0"。デバイス番号 0 からの相対を Z で指定する書き方に使う。
    # PC を指す layout.pc_addr とは別物なので混同しないこと
    def indexed_base = "#{layout.device_name}0"

    # 固定領域をインデックス修飾で指すときの基点
    #
    # **バンクの先頭デバイス** (バンク 3 なら ZF98304)。Z に載るのはそこからの
    # オフセットだけなので、16 ビットで足ります。バンクの切り替えは要りません
    def fixed_indexed_base = layout.fixed_device(0)

    # --- Z に載せたアドレスで 1 ワードを指す ---
    #
    # **区切り記号が機種で違います** (`EM0:Z3` と `D0Z3`)。生成コードは
    # インデックスレジスタを算法全体の一時変数に使っているので、そこは
    # 機種によらず同じまま、指し方だけを差し替えます。
    def word_at(z, offset = 0)  = "#{layout.device_name}#{offset}:Z#{z}"
    def fixed_at(z, offset = 0) = "#{layout.fixed_device(offset)}:Z#{z}"

    # --- インスタンス相対のデバイス参照 ---

    # ブロック内の固定位置を指す (16ビット)
    def state(addr) = "#{layout.device_name}#{layout.offset_of(addr)}:Z#{Z_INSTANCE}"

    # ブロック内の固定位置を指す (32ビット)
    def state_long(addr) = "#{layout.device_name}#{layout.offset_of(addr)}.L:Z#{Z_INSTANCE}"

    # ブロック内の固定位置を実数として指す (デバイス書き込みの型合わせ用)
    def state_float(addr) = "#{layout.device_name}#{layout.offset_of(addr)}.F:Z#{Z_INSTANCE}"

    # Z に絶対アドレスを組み立てる式の末尾に足す項
    def block_offset(base) = "#{layout.offset_of(base)} + Z#{Z_INSTANCE}"

    # --- 経過時間 ---
    #
    # **インスタンスをまたいで 1 つなので絶対アドレスで指します。** Z の
    # 退避先と同じ扱いで、インスタンスループの外 (頭出しの前) から触ります。

    def ticks_ref     = layout.device_long(layout.ticks_addr)
    def tick_prev_ref = layout.device(layout.tick_prev_addr)

    # クロックパルスを写す値スロットのタグと値
    def clock_tag_ref(period)   = layout.device(layout.clock_tag_addr(period))
    def clock_value_ref(period) = layout.device(layout.clock_value_addr(period))

    # クロックパルス。**KV はデバイスをそのまま書けます**
    def tick_pulse_ref(device, _period) = device

    # 初回スキャンの接点も同じ。そのまま書けます
    def first_scan_ref(device) = device

    # 実行中の irep の領域を指す項
    #
    # irep が複数になったため、バイトコード・定数プール・シンボル表の位置は
    # 定数ではありません。切り替え時に VM 状態へ写した値を使います。
    #
    # 固定領域 (FM) の位置は **絶対アドレス**で持ちます。FM は 0-32767 なので
    # Z に載り、インスタンスごとの先頭を足す必要がありません。
    # 可変領域 (EM) はブロック先頭からのオフセットなので Z9 を足します。
    def bytecode_offset   = state(layout.cur_bytecode_addr)
    def pool_offset       = state(layout.cur_pool_addr)
    def symbols_offset    = state(layout.cur_symbols_addr)
    def irep_table_offset = state(layout.irep_table_addr_addr)

    # 固定領域の位置。インスタンスごとに違うため先頭からの相対で組み立てる
    def fixed_offset(base) = "#{irep_table_offset} + #{layout.fixed_offset_of(base)}"

    def reg_offset = "#{state(layout.reg_base_addr)} + Z#{Z_INSTANCE}"

    # Z の退避先。インスタンスループの外で 1 回だけ触るので絶対アドレス
    def z_save(z) = layout.device(layout.z_save_addr(z))

    # --- ラダーのデバイスを指す ---

    # 幅を指定して読む。**値の式を返します**
    #
    # KV は幅をサフィックスで選べるので 1 つの式で済みます。文は出しません。
    def device_read(device, access, z) = "#{device.name}0.#{ACCESS_SUFFIX.fetch(access)}:Z#{z}"

    # 幅を指定して書く
    def device_write(device, access, z, source)
      @emitter.line "#{device_read(device, access, z)} = #{source.value}"
    end

    # 個別ビット
    def bit_ref(device, z) = "#{device.name}0:Z#{z}"

    # ワードデバイスから 1 ワードそのまま
    #
    # **中身を解釈しません。** 文字列のバイト列を運ぶだけなので、ビット列が
    # 保てれば符号は問いません。EM は既定が符号なしなので `.U` を付けます。
    def raw_word(device, z) = "#{device.name}0.U:Z#{z}"

    # 1 ワードを上位・下位のバイトに分ける
    #
    # **EM は符号なしなので割るだけです。**
    def split_word_bytes(low:, high:)
      @emitter.line "Z#{high} = Z#{low} / 256"
      @emitter.line "Z#{low} = Z#{low} - Z#{high} * 256"
    end

    # その場で上位バイトだけにする
    def high_byte_of(target) = @emitter.line "#{target} = #{target} / 256"

    # その場で下位バイトだけにする。temp は空いている Z
    def low_byte_of(target, temp)
      @emitter.line "Z#{temp} = #{target} / 256"
      @emitter.line "#{target} = #{target} - Z#{temp} * 256"
    end

    # --- ビットをずらす・重ねる ---

    # 桁数だけずらす。**桁数は変数で構いません**
    def shift(target, amount, left:)
      @emitter.line "#{target} = #{left ? "SLA" : "SRA"}(#{target}, #{amount})"
    end

    # ビット演算。**ワードのまま書けます**
    def bit_op(target, lhs, operator, rhs)
      @emitter.line "#{target} = #{lhs} #{operator} #{rhs}"
    end

    # --- Z に載せたアドレスの 32 ビット ---

    # 読む。**幅をデバイスに付けるので 1 つの式です**
    def long_at(z, offset, _scratch) = "#{layout.device_name}#{offset}.L:Z#{z}"

    def write_long_at(z, offset, source)
      @emitter.line "#{long_at(z, offset, nil)} = #{source.value}"
    end

    # --- 符号拡張 ---

    # 16 ビットオペランドを符号付きとして読み直す
    #
    # **EM は符号なしなので引いて直します。** ビット列は変わりません。

    def normalize_signed16(var)
      @emitter.if_("#{var} >= 32768") { @emitter.line "#{var} = #{var} - 65536" }
    end

    # bits ビットの値を符号拡張して 32 ビットスクラッチに置く
    #
    # **EM は符号なしなので上位ワードを手で埋めます。** 16 ビット未満の値は
    # 下位ワードも詰め直します。符号なしのまま引き算すると桁が壊れるためです。
    def sign_extend(value, bits)
      lo = @emitter.scratch_lo
      hi = @emitter.scratch_hi
      @emitter.line "#{lo} = #{value}"
      @emitter.line "#{hi} = 0"
      @emitter.if_("#{value} >= #{1 << (bits - 1)}") do
        @emitter.line "#{lo} = #{value} + #{0x1_0000 - (1 << bits)}" if bits < 16
        @emitter.line "#{hi} = 65535"
      end
    end

    # 符号を反転した値
    #
    # **16 ビットが 2 つで 32 ビットを作ります。** 下位に 0 - 値、上位は 0 か
    # 65535 (負なら全ビット 1)。KV の EM はサフィックス無しだと 16 ビット
    # 符号なしなので、そのままでは負の数を書けません。
    def negate(value)
      lo = state(layout.temp32_addr)
      hi = state(layout.temp32_addr + 1)
      @emitter.note "2の補数を32ビットで組み立てる"
      @emitter.line "#{lo} = 0 - #{value}"
      @emitter.line "#{hi} = 0"
      @emitter.if_("#{value} <> 0") { @emitter.line "#{hi} = 65535" }
      state_long(layout.temp32_addr)
    end

    # --- インスタンスループ ---

    # 実行するインスタンスを順に巡る
    #
    # **ブロック先頭そのものをループ変数にします。** インスタンス番号を別に
    # 持たずに済みます。instances が 1 でも同じ形にして経路を 1 本に保ちます。
    def each_instance
      @emitter.note "インスタンスごとの実行 (ブロック先頭を Z#{Z_INSTANCE} に載せる)"
      @emitter.note "instances = #{layout.instances}"
      @emitter.line "FOR Z#{Z_INSTANCE} = #{layout.base} TO #{layout.last_origin} " \
                    "STEP #{layout.instance_size}"
      @emitter.indent
      yield
      @emitter.dedent
      @emitter.line "NEXT"
    end

    # レジスタファイルを 0 で埋める
    #
    # **ワード単位で潰します。** スロット先頭の型タグも 0 (TT_EMPTY) になります。
    def clear_register_file(z)
      last = layout.reg_slot_addr(layout.max_regs) - 1
      @emitter.note "レジスタファイルクリア " \
                    "(ブロック先頭 +#{layout.offset_of(layout.reg_file_base)} から " \
                    "#{layout.max_regs}スロット × #{VmConstants::SLOT_WORDS}ワード)"
      @emitter.note "スロット先頭の型タグも 0 (TT_EMPTY) になる"
      @emitter.line "FOR Z#{z} = #{block_offset(layout.reg_file_base)} " \
                    "TO #{block_offset(last)}"
      @emitter.indent
      @emitter.line "#{indexed_base}:Z#{z} = 0"
      @emitter.dedent
      @emitter.line "NEXT"
    end

    # 汎用グローバル変数を潰す。**型タグごと 0 にします**
    def clear_general_globals(z)
      last = layout.general_global_slot_addr(layout.max_globals) - 1
      @emitter.note "汎用グローバル変数クリア " \
                    "(#{layout.max_globals}スロット × #{VmConstants::SLOT_WORDS}ワード)"
      @emitter.line "FOR Z#{z} = #{block_offset(layout.general_global_base)} " \
                    "TO #{block_offset(last)}"
      @emitter.indent
      @emitter.line "#{indexed_base}:Z#{z} = 0"
      @emitter.dedent
      @emitter.line "NEXT"
    end

    # --- 命令ごとの下準備 ---

    # **要りません。** アドレスは Z に組み立てるので、命令ごとに
    # 用意しておくものがありません。
    def prepare_instruction = nil


    # --- 値スロット ---

    # レジスタ窓の index_expr 番目のスロット
    #
    # **呼ぶ側は「何番目のレジスタか」だけを言います。** ワード数を掛けて
    # 基点を足すのは KV がアドレスを作る手順で、MELSEC は添字で直接指します。
    def reg_slot(key, index_expr, z: nil)
      slot_ref(key, index_expr, reg_offset, z: z)
    end

    # 定数プールの index_expr 番目。**固定領域 (FM) にあります**
    def pool_slot(key, index_expr, z: nil)
      slot_ref(key, index_expr, pool_offset, z: z,
               device: layout.fixed_device_name, device_base: layout.fixed_host_base)
    end

    # 別のフレームのレジスタ
    #
    # **base_expr はブロック先頭からの語数**です。デバイスを絶対アドレスで
    # 指すので、ここでブロック先頭を足します。足す側を機種に任せているのは、
    # 型付きラベルの配列は先頭からの添字で指すためです。
    def frame_slot(key, index_expr, base_expr, z: nil)
      slot_ref(key, index_expr, "#{base_expr} + Z#{Z_INSTANCE}", z: z)
    end

    # 既に Z に載っている先頭アドレスを値スロットとして扱う
    #
    # 呼ぶ側が FOR の中などで自分で載せた場合に使います。**KV の作り方に
    # 踏み込む口**なので、MELSEC ではこれを使う経路そのものが変わります。
    def slot_on(z) = build_slot(z, layout.device_name)

    # 命令 1 つを出し終えたら忘れる。次の命令では Z を組み直す
    def forget_slots = @slot_cache.clear

    # --- バイトコード ---

    # 現在位置を読み、PC を 1 つ進める
    #
    # 固定領域はインデックス修飾でしか指せないので、アドレスを Z に載せてから
    # 読みます。MELSEC は `VMBC[VMPC]` の 1 文で済みます。
    def read_bytecode_into(dest)
      pc = state(layout.pc_addr)
      @emitter.line "Z1 = #{pc} + #{bytecode_offset}"
      @emitter.line "#{dest} = #{fixed_indexed_base}:Z1"
      @emitter.line "#{pc} = #{pc} + 1"
    end

    # 次の 1 バイトを覗く。**PC は進めません**
    #
    # 命令の取り込みで前処理を実行する命令 (`OP_SSEND`) が使います。枝の中で
    # もう一度読み直すので、ここで進めると 1 バイトずれます。
    def peek_bytecode_into(dest)
      @emitter.line "Z1 = #{state(layout.pc_addr)} + #{bytecode_offset}"
      @emitter.line "#{dest} = #{fixed_indexed_base}:Z1"
    end

    private

    # スロットの先頭アドレスを Z に載せ、その Z を指す Slot を返す
    #
    # **同じスロットを 2 度指すときは行を出しません** (key で覚えます)。
    # 命令 1 つの中で R[a] を何度も触るため、毎回 Z を組み直すと無駄が出ます。
    #
    # **覚えた行がどの枝の中だったかも覚えます。** 別の枝から使おうとすると
    # 止めます。載せる行を通らずに Z を読むことになり、生成コードは通って
    # しまうので実機で初めて分かります (OP_SEND のクラスの行がそうでした)。
    def slot_ref(key, index_expr, base_expr, z: nil, device: layout.device_name, device_base: 0)
      if (cached = @slot_cache[key])
        slot, path = cached
        return slot if branch_reachable?(path)

        raise GeneratorError,
              "#{key.inspect} のアドレスを載せた行は別の枝の中にあります。" \
              "枝に入る前に載せてください (載せた枝 #{path.inspect} / " \
              "いまの枝 #{@emitter.block_path.inspect})"
      end

      z ||= key == [:reg, :a] ? Z_PRIMARY : Z_SECONDARY
      @emitter.line "Z#{z} = #{words_of(index_expr)} + #{base_expr}"
      @slot_cache[key] = [build_slot(z, device, device_base), @emitter.block_path]
      @slot_cache[key].first
    end

    # 覚えた枝がいまの枝から見て手前にあるか (道筋の前方一致)
    def branch_reachable?(path)
      now = @emitter.block_path
      path.each_with_index.all? { |id, i| now[i] == id }
    end

    # 添字をワード単位に直す
    #
    # **足し算を含む添字は括弧で囲みます。** `a + 1 * 4` は `a + 4` になって
    # しまい、隣ではなく 4 つ先のスロットを指します。
    #
    # 0 番目は掛けても 0 なので、掛け算そのものを出しません。
    def words_of(index_expr)
      return "0" if index_expr == "0"

      expr = index_expr.include?(" ") ? "(#{index_expr})" : index_expr
      "#{expr} * #{VmConstants::SLOT_WORDS}"
    end

    # Z 1 本でタグと値の両方を指す。**型サフィックスはデバイス側**に付ける
    #
    # `device_base` は固定領域のためのものです。**バンクの先頭デバイスが
    # 入ります。** Z に載っているのはそこからのオフセットなので、ここで足します
    def build_slot(z, device, device_base = 0)
      value = device_base + VmConstants::SLOT_VALUE_OFFSET
      Slot.new("#{device}#{device_base + VmConstants::SLOT_TYPE_OFFSET}:Z#{z}",
               "#{device}#{value}.L:Z#{z}",
               "#{device}#{value}.F:Z#{z}",
               ->(offset) { "#{device}#{value + offset}:Z#{z}" })
    end

  end

  # MELSEC Q (GX Works2 の ST) のデバイスの指し方
  #
  # **デバイスに割り付けた型付きラベルで指します。** 生のワードデバイスを素の
  # 式で足すと 16 ビットで計算され、**エラーにならないまま答えだけ狂います**
  # (実機で確認済み、doc/melsec.md)。ラベルなら型があるので起きません。
  #
  # ## 構造体がスロットと一致する
  #
  # faRuby のスロットは 4 ワード (タグ 1 + 値 2 + 予備 1)。MELSEC の構造体は
  # 詰め物が入らず 4 ワードちょうどなので、そのまま重なります (実機で確認済み)。
  #
  #   TYPE VMSLOT : STRUCT SLTAG : INT; SLNUM : DINT; SLPAD : INT; END_STRUCT
  #
  #   KV      Z1 := D7:Z9 * 4 + D32:Z9 + Z9;
  #           D1.L:Z1 := D1.L:Z2;
  #   MELSEC  VMREG[VMOPA].SLNUM := VMREG[VMOPB].SLNUM;
  #
  # **添字がレジスタ番号そのもの**なので、アドレス計算が要りません。値を実数
  # として読むときは、同じアドレスに重ねた REAL 版の構造体を使います。
  #
  # ## 名前の付け方
  #
  # **デバイス名に見える名前も予約語も使えません** (`BC` は B デバイスの 0x0C、
  # `VAL` は予約語)。ラベルは `VM`、構造体のメンバは `SL` を頭に付けます。
  class MelsecDevices
    include VmConstants

    include SavesIndexRegisters

    # VM 状態のラベルは MemoryLayout の OFFSET_* から名前を作ります。
    # **配置とラベルが 1 つの出どころから出る**ので、ずれません
    STATE_PREFIX = "VM"

    # 可変領域にかぶせる構造体配列
    #
    # **スロットはすべて 4 ワード境界にあります。** レジスタも汎用グローバル変数も
    # 配列プールも、同じ領域の別の場所というだけなので、1 本でまとめて指せます。
    # ワードオフセットを 4 で割れば添字になります。
    SLOT   = "VMSLOT"    # 可変領域の値スロット (タグ + 32 ビット値)
    SLOTF  = "VMSLOTF"   # 同じ場所を実数で
    # 固定領域にも同じ形をかぶせます。定数プールがスロットの並びだからです
    FIXED_SLOT  = "VMFSLOT"
    FIXED_SLOTF = "VMFSLOTF"
    FIXED_SLOTW = "VMFSLOTW"   # 同じ場所を 16 ビット 2 つで
    # 値を 16 ビット 2 つとして見る形。デバイス参照が種別・幅・アドレスを
    # 2 ワードに詰めるので、そこだけこちらで触ります
    SLOTW  = "VMSLOTW"

    # スロットの型名。**ラベル名と別にします。** GX Works2 は型の欄に
    # 構造体名を書くので、同じ名前だと読む人がどちらか分かりません
    SLOT_TYPE       = "VMSLOTT"
    SLOT_FLOAT_TYPE = "VMSLOTFT"
    SLOT_WORD_TYPE  = "VMSLOTWT"

    # 詰め物。**faRuby のスロットは 4 ワードです** (タグ 1 + 値 2 + 予備 1)。
    # 三菱の構造体は詰め物が入らないので、この 1 語で 4 に揃えます
    PAD = "SLPAD"
    WORDS  = %w[SLW0 SLW1].freeze
    TAG    = "SLTAG"
    NUM    = "SLNUM"

    # 固定領域 (ZR) を 16 ビットで読む配列。バイトコードと表
    FIXED_WORD = "VMCODE"

    # 固定領域のデバイス。**ZR にバンクはありません**
    #
    # 名前は配置が持ちます (`memory.fixed_device`)。ホストから見た名前も
    # 同じなので、スクリプトとホストでアドレスが食い違いません。
    def fixed_device = layout.fixed_device_name

    # インデックスレジスタの退避先 (VM 状態の中に 9 語)
    Z_SAVE = "VMZSAVE"

    # クロックパルス。**デバイスを直に書けないのでラベルにします**
    TICK_PULSE = "VMTICKPULSE"

    # 初回スキャンの接点。これもラベルにします
    FIRST_SCAN = "VMFIRSTSCAN"

    # ビットの型名。**`BOOL` ではありません** (GX Works2 が弾きます)
    BIT_TYPE = "BIT"

    attr_reader :layout

    def initialize(layout, emitter = nil, labels = {}, retained_devices: [])
      @layout = layout
      @emitter = emitter
      @labels = labels
      @retained_devices = retained_devices
      register_arrays
    end

    # ラベルを保持クラスにするデバイスの頭文字
    #
    # **ラッチした領域に割り付けたラベルは `VAR_GLOBAL` だと変換が
    # 通りません** (GX Works3。GX Works2 にはこの検査がありませんでした)。
    #
    # iQ-R は可変領域 (D) も固定領域 (ZR) もラッチにしてあります
    # (PLC パラメータの保存領域設定)。**特殊リレー (SM) は入りません** —
    # ラッチの範囲ではなく、システムが持つデバイスです。
    attr_reader :retained_devices

    # 配ったラベルの定義。**生成コードと 1 つの出どころから出ます**
    #
    # 手で作ると必ずずれるので、指した先をそのまま定義として書き出します。
    attr_reader :labels

    Label = Struct.new(:name, :type, :device, :comment)

    # --- VM 状態 ---
    #
    # 16 ビットも 32 ビットも同じラベルです。**型はラベル定義が持ちます。**
    # KV は `.L` の付け外しで幅を選びましたが、こちらは型付きなので要りません。

    def state(addr) = state_label(addr)

    # --- 経過時間 ---
    #
    # **インスタンスは 1 つなので VM 状態のラベルがそのまま使えます。**
    # KV は絶対アドレスで指しましたが、三菱はブロックが 1 つしかないため
    # 置き場所が VM 状態と重なります (`base` = `origin`)。
    def ticks_ref     = state_long(layout.ticks_addr)
    def tick_prev_ref = state(layout.tick_prev_addr)

    def clock_tag_ref(period)   = state(layout.clock_tag_addr(period))
    def clock_value_ref(period) = state(layout.clock_value_addr(period))

    # クロックパルス。**特殊リレーもラベルを通して触ります**
    #
    # 周期ごとに別のラベルです。同じ名前に別のデバイスを割り付けられません。
    #
    # **型は `BIT` です。** IEC の表記は `BOOL` ですが、GX Works2 は
    # 「データ型が不正」で取り込みを弾きます。ワードの側が `INT` / `DINT` /
    # `REAL` と IEC の表記で通るので揃えていましたが、ビットだけ違いました。
    def tick_pulse_ref(device, period)
      remember("#{TICK_PULSE}#{period}", BIT_TYPE, device, "クロックパルス #{period}ms")
    end

    def first_scan_ref(device)
      remember(FIRST_SCAN, BIT_TYPE, device, "初回スキャンのみ ON")
    end

    # **32 ビットは別のラベルです。** 同じ 2 ワードを INT と DINT の両方で
    # 触る場所があり (`TEMP32` を下位ワードだけ書く経路)、ラベルは型が
    # 固定なので名前を分けます。重ねて割り付けます。
    def state_long(addr) = state_label(addr, long: true)

    # **実数もまた別のラベルです。** 同じ 2 ワードを DINT と REAL の両方で
    # 触るため、型が固定なラベルでは名前を分けるしかありません
    def state_float(addr) = state_label(addr, float: true)

    # OFFSET_PC なら VMPC。定数名から作るので配置と食い違いません
    #
    # 名前の無いオフセットには通し番号を振ります。32 ビットの場所の上位ワード
    # (`TEMP32` の +1 など) や、見出しコメントが一覧を並べるときに通ります。
    def state_label(addr, long: false, float: false)
      offset = layout.offset_of(addr)
      suffix, type = if float then ["F", "REAL"]
                     elsif long then ["L", "DINT"]
                     else ["", "INT"]
                     end
      name = "#{STATE_PREFIX}#{self.class.state_names[offset] || "W#{offset}"}#{suffix}"
      remember(name, type, "#{layout.device_name}#{addr}", "VM 状態 +#{offset}")
      name
    end

    # オフセット => 名前 (OFFSET_PC なら PC)
    #
    # **32 ビットの置き場は上位ワードにも名前を付けます。** 上位だけを
    # 16 ビットで書く経路があり、`VMW17` では何のことか分からないためです。
    def self.state_names
      @state_names ||= begin
        named = MemoryLayout.constants.grep(/\AOFFSET_/).to_h do |const|
          [MemoryLayout.const_get(const), const.to_s.sub("OFFSET_", "").delete("_")]
        end
        named.to_a.each_with_object(named.dup) do |(offset, name), all|
          all[offset + 1] ||= "#{name}HI" if name.include?("TEMP32")
        end
      end
    end

    # --- Z に載せたアドレスで 1 ワードを指す ---
    #
    # **区切り記号が KV と違います** (`EM0:Z3` に対して `D0Z3`)。Z を算法の
    # 一時変数として使うところは KV と同じままです。
    def word_at(z, offset = 0)  = "#{layout.device_name}#{offset}Z#{z}"
    def fixed_at(z, offset = 0) = "#{layout.fixed_device(offset)}Z#{z}"

    # --- 実行中の irep の領域 ---

    def bytecode_offset   = state(layout.cur_bytecode_addr)
    def pool_offset       = state(layout.cur_pool_addr)
    def symbols_offset    = state(layout.cur_symbols_addr)
    def irep_table_offset = state(layout.irep_table_addr_addr)

    def fixed_offset(base) = "#{irep_table_offset} + #{layout.fixed_offset_of(base)}"

    # インデックス修飾の基点。KV と同じ形で使えます
    def indexed_base = "#{layout.device_name}0"
    def fixed_indexed_base = layout.fixed_device(0)

    # Z に組み立てる絶対アドレスの項
    #
    # **1 インスタンスなので定数です。** KV はブロック先頭を Z9 に載せて
    # 足しますが、こちらは場所が動きません。
    def block_offset(base) = base.to_s

    # レジスタ窓の先頭 (ワード単位の絶対アドレス)
    def reg_offset = "#{state(layout.reg_base_addr)} + #{layout.origin}"

    # --- インスタンスループ ---

    # **ラベルは固定のアドレスに割り付けます。** インスタンスごとに場所を
    # ずらす手が無いので、いまは 1 つだけです。増やすならラベルを機数ぶん
    # 用意することになります。
    def each_instance
      unless layout.instances == 1
        raise ArgumentError, "この機種は 1 インスタンスだけです (instances: #{layout.instances})"
      end

      check_signed_word!
      check_spare_word!
      yield
    end

    # 固定領域が符号付き INT に収まるか
    #
    # **三菱のワードは符号付きです** (-32768〜32767)。固定領域のアドレスは
    # ラベル配列の添字とインデックスレジスタ Z に載るので、32767 を超えると
    # 負に回り込みます。**1 バンク (32768 ワード) ちょうどまでなら、最後の
    # アドレスが 32767 なので収まります** (doc/melsec.md)。
    def check_signed_word!
      return if layout.fixed_last_addr <= WORD_MAX

      raise ArgumentError,
            "固定領域が符号付き INT を超えます " \
            "(先頭から #{layout.fixed_last_addr} ワード目 > #{WORD_MAX})。" \
            "**三菱のワードは符号付きです** — 1 インスタンスを #{WORD_MAX + 1} " \
            "ワード以内にしてください"
    end

    # 符号付き 16 ビットの上限
    WORD_MAX = 32_767

    # 配列の後ろに 1 語空いているか
    #
    # **GX Works2 は添字付きのアクセスを「先頭 + 要素数」を基準に組み立てます。**
    # 配列がデバイスの端で終わると、その基準が実在しないデバイスを指して
    # OPERATION ERROR になります (実機で確認)。中身の分だけ宣言しているので、
    # 切り上げの余りがそのまま逃げ場になります。
    def check_spare_word!
      return if layout.fixed_origin + layout.fixed_content_size <= WORD_MAX

      raise ArgumentError,
            "固定領域の後ろに 1 語も残りません " \
            "(配列の次が #{layout.fixed_origin + layout.fixed_content_size} > #{WORD_MAX})。" \
            "**GX Works2 は配列の「先頭 + 要素数」を基準に添字を組み立てます** — " \
            "中身を #{WORD_MAX} ワード以内にしてください"
    end

    # レジスタファイルを 0 で埋める
    #
    # **型タグだけ潰せば足ります。** 0 は TT_EMPTY で、値は型が決まるまで
    # 読まれません。KV はワード単位で全部潰しますが、構造体ならメンバを
    # 名指しできます。
    def clear_register_file(_z)
      counter = state(layout.loop_counter_addr)
      first = layout.offset_of(layout.reg_file_base) / VmConstants::SLOT_WORDS
      @emitter.note "レジスタファイルクリア (型タグを TT_EMPTY に)"
      @emitter.line "FOR #{counter} = #{first} TO #{first + layout.max_regs - 1}"
      @emitter.indent
      @emitter.line "#{SLOT}[#{counter}].#{TAG} = 0"
      @emitter.dedent
      @emitter.line "NEXT"
    end

    # 汎用グローバル変数を潰す。**型タグだけで足ります**
    #
    # 偽になれば Ruby からは未代入と見分けが付きません。値ワードは次に
    # 代入されたときに型タグごと書き換わります。
    def clear_general_globals(_z)
      counter = state(layout.loop_counter_addr)
      first = layout.offset_of(layout.general_global_base) / VmConstants::SLOT_WORDS
      @emitter.note "汎用グローバル変数クリア (型タグを TT_EMPTY に)"
      @emitter.line "FOR #{counter} = #{first} TO #{first + layout.max_globals - 1}"
      @emitter.indent
      @emitter.line "#{SLOT}[#{counter}].#{TAG} = 0"
      @emitter.dedent
      @emitter.line "NEXT"
    end

    # --- インデックスレジスタ ---

    # 退避先。VM 状態の中に 9 語並べた配列で持ちます
    #
    # **生成コードは Z を算法の一時変数に使います** (`Z3 = ...`)。ラダーと
    # 取り合う資源なので、KV と同じく退避して戻します。
    def z_save(z) = "#{Z_SAVE}[#{z - 1}]"

    # --- ラダーのデバイスを指す ---

    # 幅を指定して読む。**値の式を返します**
    #
    # **三菱に幅のサフィックスがありません。** 代わりの手が 2 つあります。
    #
    # ビットデバイスは桁指定が使えます (`K4M0Z6` で 16 個、`K8M0Z6` で 32 個)。
    # インデックス修飾と併用でき、1 文で読めます (実機で確認済み)。
    #
    # **ワードデバイスに 32 ビットの書き方はありません。** 16 ビット 2 回に開いて
    # スクラッチの重ね合わせに載せ、そこを指します。実数は同じ場所を REAL で
    # 読み替えるだけで、変換は入りません。
    def device_read(device, access, z)
      case access
      when ACCESS_L, ACCESS_D then long_read(device, z)
      when ACCESS_F then float_read(device, z)
      when ACCESS_U then unsigned_read(device, z)
      else word_ref(device, z)
      end
    end

    # 幅を指定して書く
    def device_write(device, access, z, source)
      case access
      when ACCESS_L, ACCESS_D then long_write(device, z, source)
      when ACCESS_F then float_write(device, z, source)
      else @emitter.line "#{word_ref(device, z)} = #{source.long}"
      end
    end

    # 個別ビット。**区切り記号が無いだけです** (`MR0:Z6` に対して `M0Z6`)
    def bit_ref(device, z) = "#{device.name}0Z#{z}"

    # 何もしない文
    #
    # **GX Works2 は文の無い分岐を通しません。** 注釈だけで閉じている分岐に
    # 1 つ置きます。
    #
    # 行き先は**振り分け用の写し**です。1 本にまとめた三菱では組ごとの関門が
    # 無く、この 1 語は誰も読みません。
    #
    # **自己代入は使いません。** ループの制御変数を使って弾かれたことがあり
    # (「1 番目の引数に不正な値」)、制御変数だからか自己代入だからかを
    # 確かめていません。定数を入れればどちらでもありません。
    def noop_statement = "#{state(layout.dispatch_addr)} = 0"

    # ワードデバイスから 1 ワードそのまま
    #
    # **中身を解釈しません。** 文字列のバイト列を運ぶだけなので、ビット列が
    # 保てれば符号は問いません。運び先の Z も 16 ビット符号付きです。
    def raw_word(device, z) = "#{device.name}0Z#{z}"

    # 1 ワードを上位・下位のバイトに分ける
    #
    # **Z は符号付きです。** 0x80 以上のバイトを上位に持つワードは負になり、
    # 0 方向へ切り捨てる割り算では正しいバイトが出ません (日本語は 1 文字
    # 3 バイトで必ず該当します)。商と余りを求めてから符号ぶんを戻します。
    #
    #   0xE382 → 商 -28 余り -126
    #          → 余りに 256 を足して 130 (0x82)、商を 1 減らして -29
    #          → 商に 256 を足して 227 (0xE3)
    def split_word_bytes(low:, high:)
      lo = "Z#{low}"
      hi = "Z#{high}"
      @emitter.line "#{hi} = #{lo} / 256"
      @emitter.line "#{lo} = #{lo} - #{hi} * 256"
      @emitter.if_("#{lo} < 0") do
        @emitter.line "#{lo} = #{lo} + 256"
        @emitter.line "#{hi} = #{hi} - 1"
      end
      @emitter.if_("#{hi} < 0") { @emitter.line "#{hi} = #{hi} + 256" }
    end

    # その場で上位バイトだけにする
    #
    # **空いている Z がありません。** 振り分け用の写しを一時置きに使います。
    # 1 本にまとめた三菱ではこの 1 語を誰も読みません。
    def high_byte_of(target)
      spare = state(layout.dispatch_addr)
      @emitter.line "#{spare} = #{target} / 256"
      @emitter.line "#{target} = #{target} - #{spare} * 256"
      @emitter.if_("#{target} < 0") { @emitter.line "#{spare} = #{spare} - 1" }
      @emitter.if_("#{spare} < 0") { @emitter.line "#{spare} = #{spare} + 256" }
      @emitter.line "#{target} = #{spare}"
    end

    # その場で下位バイトだけにする。**余りが負なら 256 を足します**
    def low_byte_of(target, temp)
      @emitter.line "Z#{temp} = #{target} / 256"
      @emitter.line "#{target} = #{target} - Z#{temp} * 256"
      @emitter.if_("#{target} < 0") { @emitter.line "#{target} = #{target} + 256" }
    end

    # --- ビットをずらす・重ねる ---

    # 桁数だけずらす
    #
    # **`SHR` / `SHL` は使えません。** 桁数に定数しか置けず、faRuby は
    # 実行時に決まる桁数でずらします。掛け算・割り算に開きます。
    #
    # 桁数を 5 段に分けて、立っている桁のぶんだけ掛け (割り) ます。ループを
    # 回すより短く、**インデックスレジスタも余分なスクラッチも要りません**。
    # ここへ来る値は正で、桁数は 0-31 です (呼ぶ側が保証します)。
    #
    # **桁数は壊れます。** どの分岐でも読み終えた後なので構いません。
    def shift(target, amount, left:)
      SHIFT_STEPS.each do |bits|
        @emitter.if_("#{amount} >= #{bits}") do
          @emitter.line "#{target} = #{target} #{left ? "*" : "/"} #{1 << bits}"
          @emitter.line "#{amount} = #{amount} - #{bits}" unless bits == 1
        end
      end
    end

    # 5 段に分けた桁数。16 + 8 + 4 + 2 + 1 で 0-31 を表せます
    SHIFT_STEPS = [16, 8, 4, 2, 1].freeze

    # ビット演算
    #
    # **`AND` / `OR` / `XOR` はビット列型しか取りません。** 32 ビット整数は
    # そのまま渡せないので、ビット列に読み替えてから戻します。値は変わりません。
    def bit_op(target, lhs, operator, rhs)
      @emitter.line "#{target} = DWORD_TO_DINT(#{as_bits(lhs)} #{operator} #{as_bits(rhs)})"
    end

    # **`DWORD#1` とは書けません。** `D#` を時間の定数と読まれます。
    # 数も変換に通します
    def as_bits(expr) = "DINT_TO_DWORD(#{expr})"

    # --- Z に載せたアドレスの 32 ビット ---

    # 読む。**16 ビット 2 回に開いてスクラッチへ載せ、そこを指します**
    #
    # ラベルは型が固定なので、任意のアドレスを 32 ビットで指す書き方が
    # ありません。重ね合わせを持っているスクラッチを経由します。
    def long_at(z, offset, scratch)
      @emitter.line "#{state(scratch)} = #{word_at(z, offset)}"
      @emitter.line "#{state(scratch + 1)} = #{word_at(z, offset + 1)}"
      state_long(scratch)
    end

    def write_long_at(z, offset, source)
      @emitter.line "#{word_at(z, offset)} = #{source.lo}"
      @emitter.line "#{word_at(z, offset + 1)} = #{source.hi}"
    end

    # --- 符号拡張 ---

    # 16 ビットオペランドを符号付きとして読み直す
    #
    # **何もしません。** ラベルが符号付き INT で、取り込みの `Z3 * 256 + Z4`
    # が 2 の補数で一周するため、その時点ですでに符号付きの値です。KV のように
    # 65536 を引くと、比較の 32768 も引く数も符号付き INT に入りません。
    def normalize_signed16(var) = nil

    # bits ビットの値を符号拡張して 32 ビットスクラッチに置く
    #
    # **ラベルに型があるので変換 1 文です。** オペランドは符号付き INT で、
    # 取り込みの `Z3 * 256 + Z4` が 2 の補数で一周するため、その時点で
    # すでに符号付きの値になっています。あとは幅を広げるだけです。
    #
    # KV のように上位ワードを 65535 で埋める手は使えません。符号付き INT に
    # 入らないためです。
    def sign_extend(value, bits)
      raise ArgumentError, "16 ビット未満は符号付き INT に収まりません (#{bits})" if bits < 16

      @emitter.line "#{@emitter.scratch32} = #{value}"
    end

    # 符号を反転した値。**型があるので 1 文です**
    #
    # KV は 16 ビットを 2 つ並べて 32 ビットを組み立てますが、こちらは
    # そのまま書けます。オペランドは INT なので変換を挟みます。
    def negate(value) = "0 - #{value}"

    # --- 命令ごとの下準備 ---

    # レジスタ窓の先頭をスロット単位に直しておく
    #
    # **添字はスロット番号なので、ワード単位の REG_BASE を 4 で割ります。**
    # レジスタを触るたびに割ると嵩むため、命令の取り込みで 1 回だけ割って
    # 置いておきます。呼び出しフレームで窓が動いても、次の命令で作り直されます。
    def prepare_instruction
      @emitter.note "レジスタ窓の先頭をスロット単位に直す (添字に使う)"
      @emitter.line "#{state(layout.reg_slot_base_addr)} = " \
                    "#{state(layout.reg_base_addr)} / #{VmConstants::SLOT_WORDS}"
    end

    # --- 値スロット ---
    #
    # **行を出しません。** KV はアドレスを Z に載せる文が要りましたが、
    # 構造体の添字はそのまま書けます。

    def reg_slot(_key, index_expr, z: nil)
      slot_at("#{state(layout.reg_slot_base_addr)} + #{index_expr}")
    end

    # 定数プールは固定領域にあります。**同じ形の配列をかぶせて添字で指します**
    #
    # プールの先頭はワード単位なので 4 で割って添字にします。irep ごとに
    # 位置が違うため、割り算は実行時になります。
    def pool_slot(_key, index_expr, z: nil)
      base = "(#{pool_offset}) / #{VmConstants::SLOT_WORDS}"
      slot_at("#{base} + #{index_expr}", FIXED_SLOT, FIXED_SLOTF, FIXED_SLOTW)
    end

    # 別のフレームのレジスタ
    #
    # **base_expr はブロック先頭からの語数**なので、そのまま添字に直せます。
    # 配列がブロックの先頭に割り付けてあるためです (KV は絶対アドレスを作ります)。
    def frame_slot(_key, index_expr, base_expr, z: nil)
      slot_at("(#{base_expr}) / #{VmConstants::SLOT_WORDS} + #{index_expr}")
    end

    # Z に載せたワードアドレスをスロットとして扱う
    #
    # **4 で割って添字にします。** シンボル表が持っているのはワードアドレス
    # なので、汎用グローバル変数の経路がここを通ります。
    # Z に載せた**絶対アドレス**のスロット
    #
    # **配列はブロックの先頭から始まります。** Z が持つのは絶対アドレスなので、
    # 先頭を引いてから添字に直します。KV はデバイスを絶対アドレスで指すので
    # 引く必要がありませんでした。
    def slot_on(z)
      slot_at("(Z#{z} - #{layout.origin}) / #{VmConstants::SLOT_WORDS}")
    end

    # 覚えておく必要がありません (行を出さないため)
    def forget_slots = nil

    # --- バイトコード ---

    # 現在位置を読み、PC を 1 つ進める。**1 文で済みます**
    def read_bytecode_into(dest)
      pc = state(layout.pc_addr)
      @emitter.line "#{dest} = #{FIXED_WORD}[#{pc} + #{bytecode_offset}]"
      @emitter.line "#{pc} = #{pc} + 1"
    end

    # 次の 1 バイトを覗く。**PC は進めません**
    def peek_bytecode_into(dest)
      @emitter.line "#{dest} = #{FIXED_WORD}[#{state(layout.pc_addr)} + #{bytecode_offset}]"
    end

    # --- 書き出し ---

    # 構造体の配列は先頭デバイスを表に書けません
    #
    # **GX Works2 が「詳細設定」の別画面で持ちます。** 表には押しボタンが
    # 出るだけなので、貼り付けでは渡せません。5 つだけ手で設定します。
    DETAIL = "詳細設定"

    def structure_label?(label) = label.type.include?("OF #{STATE_PREFIX}")

    # ラベルの区分。**ラッチデバイスに割り付けたものは保持クラス**です
    def label_class(label)
      retained = retained_devices.any? { |name| label.device.start_with?(name) }
      retained ? "VAR_GLOBAL_RETAIN" : "VAR_GLOBAL"
    end

    # 先頭デバイスを手で設定するラベル。名前 => デバイス
    def structure_labels
      labels.values.select { |l| structure_label?(l) }
            .sort_by { |l| [l.device[0], sort_key(l.device), l.name] }
            .map { |l| [l.name, l.device] }
    end

    # IEC の型を貼り付けの表の表記に直す
    JAPANESE_TYPES = { "INT" => "ワード[符号付き]", "DINT" => "ダブルワード[符号付き]",
                       "REAL" => "単精度実数", BIT_TYPE => "ビット" }.freeze

    def japanese_type(type)
      if (m = type.match(/\AARRAY \[0\.\.(\d+)\] OF (.+)\z/))
        return "#{JAPANESE_TYPES.fetch(m[2], m[2])}(0..#{m[1]})"
      end

      JAPANESE_TYPES.fetch(type, type)
    end

    # --- 取り込み用の CSV ---
    #
    # **貼り付けより確実です。** 表への貼り付けは列の数え方が版で変わり、
    # 構造体は別の画面になります。CSV はそのまま取り込めます。
    #
    # UTF-16LE、タブ区切り。**1 行目のファイル名と見出しと中身、すべて
    # 引用符で囲みます**。エンジニアリングツールが書き出すとおりです。
    #
    # **列は版で違います** (GX Works2 は 11、GX Works3 は 28)。並びも違うので、
    # 見出しの名前で値を置きます。方言が見出しを持ちます (tools/dialect.rb)。
    CSV_NAME = "faruby"

    def label_csv(header)
      rows = labels.values.sort_by { |label| [label.device[0], sort_key(label.device), label.name] }
      csv_file(header, rows.map { |label| csv_row(header.map { |c| label_cell(c, label) }) })
    end

    # 構造体 1 つぶん。**型ごとに別ファイル**です
    def structure_csv(name, header)
      members = structure_definitions.to_h[name] or
        raise ArgumentError, "知らない構造体です (#{name})"

      body = members.map do |member, type|
        csv_row(header.map { |c| { "ラベル名" => member, "データ型" => type }.fetch(c, "") })
      end
      csv_file(header, body)
    end

    # 見出し 1 つぶんの値
    #
    # **構造体の配列はデバイスを空にします。** 「詳細設定」は画面の表示で
    # あって取り込める値ではありません。先頭デバイスは別画面で設定します。
    def label_cell(column, label)
      device, address = label_device(label)
      device = address = "" if structure_label?(label)
      case column
      when "クラス" then label_class(label)
      when "ラベル名" then label.name
      when "データ型" then label.type
      when "デバイス", "割付け(デバイス/ラベル)" then device
      when "アドレス" then address
      when "外部機器からのアクセス" then "0"
      else ""
      end
    end

    def csv_file(header, body)
      ["\"#{CSV_NAME}\"", csv_row(header), *body].join("\n") + "\n"
    end

    def csv_row(cells) = cells.map { |c| "\"#{c}\"" }.join("\t")

    # 構造体の定義。ラベルより先にこちらを登録します

    #
    # **同じ 4 ワードを 3 通りに見ます。** 値が 32 ビット整数か実数か、
    # 16 ビット 2 つかは実行時にしか決まらないためです。重ねて割り付けます。
    def structure_definitions
      [[SLOT_TYPE,       [[TAG, "INT"], [NUM, "DINT"], [PAD, "INT"]]],
       [SLOT_FLOAT_TYPE, [[TAG, "INT"], [NUM, "REAL"], [PAD, "INT"]]],
       [SLOT_WORD_TYPE,  [[TAG, "INT"], [WORDS[0], "INT"], [WORDS[1], "INT"], [PAD, "INT"]]]]
    end

    private

    # 16 ビットで指す
    #
    # ビットデバイスは桁指定で 16 個まとめて (`K4M0Z6`)、ワードデバイスは
    # そのまま (`D0Z6`)。どちらも INT です。
    def word_ref(device, z, offset = 0)
      return "K4#{device.name}0Z#{z}" if device.bit?

      "#{device.name}#{offset}Z#{z}"
    end

    # 32 ビットで読む
    #
    # ビットデバイスは桁指定 1 文で済みます。ワードデバイスは 16 ビット
    # 2 回に開いて重ね合わせに載せます。
    def long_read(device, z)
      return "K8#{device.name}0Z#{z}" if device.bit?

      @emitter.line "#{@emitter.scratch_lo} = #{word_ref(device, z, 0)}"
      @emitter.line "#{@emitter.scratch_hi} = #{word_ref(device, z, 1)}"
      @emitter.scratch32
    end

    # 実数として読む
    #
    # **変換ではなくビット列の読み替えです。** 同じ 2 ワードを REAL の
    # ラベルで読みます。
    def float_read(device, z)
      if device.bit?
        @emitter.line "#{@emitter.scratch32} = K8#{device.name}0Z#{z}"
      else
        @emitter.line "#{@emitter.scratch_lo} = #{word_ref(device, z, 0)}"
        @emitter.line "#{@emitter.scratch_hi} = #{word_ref(device, z, 1)}"
      end
      state_float(layout.temp32_addr)
    end

    # 16 ビット符号なしとして読む
    #
    # **INT は符号付きなので、負なら 65536 を足して 32 ビットに広げます。**
    # KV の EM はデバイスが符号なしだったので、そのまま読めていました。
    def unsigned_read(device, z)
      value = @emitter.scratch32
      @emitter.line "#{value} = #{word_ref(device, z)}"
      @emitter.if_("#{value} < 0") { @emitter.line "#{value} = #{value} + 65536" }
      value
    end

    def long_write(device, z, source)
      return @emitter.line("K8#{device.name}0Z#{z} = #{source.long}") if device.bit?

      @emitter.line "#{word_ref(device, z, 0)} = #{source.lo}"
      @emitter.line "#{word_ref(device, z, 1)} = #{source.hi}"
    end

    # 実数を書く。**読むときと同じくビット列をそのまま移します**
    def float_write(device, z, source) = long_write(device, z, source)


    # 並び順。デバイス番号で並べると割り付けが読めます
    def sort_key(device) = device[/\d+/].to_i

    # デバイスと IEC アドレスの欄
    #
    # 16 ビットは `%MW`、32 ビットと実数は `%MD`。**領域番号は D が 0、
    # ZR が 12** です (実機で確認済み)。
    #
    # **ビットには IEC アドレスを付けません。** 割り付け先が特殊リレー (SM)
    # で、`%M` が指すのは可変領域のデバイスです。デバイス名だけ書けば
    # GX Works2 が引き受けます。
    def label_device(label)
      return [DETAIL, DETAIL] if structure_label?(label)
      return [label.device, ""] if label.type == BIT_TYPE

      area = label.device.start_with?(fixed_device) ? 12 : 0
      width = label.type.start_with?("INT", "ARRAY [0..") && !label.type.include?("VM") ? "W" : "D"
      [label.device, "%M#{width}#{area}.#{label.device[/\d+/]}"]
    end

    # 配列の型。**IEC の表記で持ちます**
    #
    # 取り込みの CSV はこの表記で、貼り付けの表は日本語です。どちらも
    # 同じところから作ります。
    def array_of(type, count) = "ARRAY [0..#{count - 1}] OF #{type}"


    # 同じ名前を 2 度覚えない。指すたびに呼ばれます


    def remember(name, type, device, comment)
      @labels[name] ||= Label.new(name, type, device, comment)
      name
    end

    # いつも要る配列を先に覚えておく
    #
    # **構造体は 3 通りに重ねます。** 値を 32 ビット・実数・16 ビット 2 つの
    # どれで読むかが実行時に決まるためです。faRuby のスロットは 4 ワード
    # (タグ 1 + 値 2 + 予備 1) で、MELSEC の構造体は詰め物が入りません。
    def register_arrays
      slots = layout.instance_size / VmConstants::SLOT_WORDS
      # **固定領域の配列は中身の分だけ宣言します。** パディングまで入れて
      # ZR の端ぴったり (ZR0-ZR32767) にすると、GX Works2 が添字付きの
      # アクセスを「先頭 + 要素数」を基準にした形に組み立てるため、実在
      # しない ZR32768 を指して OPERATION ERROR になります。8K の配置では
      # 配列 8,000 語に対しファイルレジスタが 8,192 点あり、基準の ZR8000
      # が実在していたので表に出ませんでした (実機で確認)
      fixed_words = layout.fixed_content_size
      fixed_slots = fixed_words / VmConstants::SLOT_WORDS
      variable = "#{layout.device_name}#{layout.origin}"
      fixed = "#{fixed_device}#{layout.fixed_origin}"

      remember(SLOT,  array_of(SLOT_TYPE, slots),  variable, "値スロット")
      remember(SLOTF, array_of(SLOT_FLOAT_TYPE, slots), variable, "同じ場所を実数で")
      remember(SLOTW, array_of(SLOT_WORD_TYPE, slots), variable, "同じ場所を 16 ビット 2 つで")
      remember(FIXED_SLOT,  array_of(SLOT_TYPE, fixed_slots),  fixed, "定数プール")
      remember(FIXED_SLOTF, array_of(SLOT_FLOAT_TYPE, fixed_slots), fixed, "同じ場所を実数で")
      remember(FIXED_SLOTW, array_of(SLOT_WORD_TYPE, fixed_slots), fixed,
               "同じ場所を 16 ビット 2 つで")
      remember(FIXED_WORD, array_of("INT", fixed_words), fixed, "バイトコードと表")
      remember(Z_SAVE, array_of("INT", 9),
               "#{layout.device_name}#{layout.z_save_addr(1)}", "Z の退避先")
      noop_statement
    end

    def slot_at(index_expr, array = SLOT, float_array = SLOTF, word_array = SLOTW)

      KvDevices::Slot.new("#{array}[#{index_expr}].#{TAG}",
                          "#{array}[#{index_expr}].#{NUM}",
                          "#{float_array}[#{index_expr}].#{NUM}",
                          ->(offset) { word_of(index_expr, offset, word_array) })
    end

    # 値ワードを 16 ビット単位で指す
    #
    # **構造体のメンバの一部だけを取り出す書き方がありません。** そこで、値を
    # 16 ビット 2 つとして見る形を同じアドレスに重ねてあります。デバイス参照が
    # 種別・幅・アドレスを 2 ワードに詰めるので、そこで通ります。
    def word_of(index_expr, offset, word_array = SLOTW)
      name = WORDS[offset] or
        raise ArgumentError, "値ワードは 2 つまでです (offset: #{offset})"

      "#{word_array}[#{index_expr}].#{name}"
    end
  end
end
