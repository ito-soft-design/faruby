# frozen_string_literal: true

# PLC メモリ配置
#
# 設定 (faruby_default.yml / faruby.yml の memory 節) から各領域のアドレスを
# 計算します。ラダーが使用していない領域へ丸ごと移動できるよう、すべての
# アドレスは base からの相対で決まります。
#
# 領域は **実行中に変わるもの (EM)** と **変わらないもの (FM)** に分かれます。
# どちらもインスタンスごとにブロックを並べます。
#
#   可変 (EM)  base + n * instance_size
#   固定 (FM)  fixed_base + n * fixed_instance_size
#
# 可変ブロックの配置:
#
#   +0                    VM状態 (VM_STATE_WORDS)
#                         レジスタスタック      max_regs    × 4
#                         呼び出しスタック      max_frames  × 10
#                         メソッド表            max_classes × max_methods
#                         汎用グローバル変数    max_globals × 4
#                         配列プール            max_arrays  × (4 + max_array_len × 4)
#
# 固定ブロックの配置:
#
#   +0                    IREPテーブル          max_ireps   × 8
#                         バイトコード          max_bytecode
#                         定数プール            max_pool    × 4
#                         シンボル表            max_symbols × 4
#                         文字列定数            max_string_words
#                         クラス表              max_classes
#
# バイトコード・定数プール・シンボル表は **全 irep 分をまとめた領域**です。
# irep ごとの位置は IREP テーブルに入れ、実行時にそこから引きます。
# 子 irep (メソッドの本体) を扱うために、アドレスを定数で焼き込めなくなりました。
#
# ## 固定領域は ZF をバンクの先頭から相対で指す
#
# **スクリプトもホストも同じ ZF の絶対アドレスで触ります。** 配置は 0 を基点に
# 計算し、指すときだけ `fixed_bank` の先頭デバイスを足します。バンク 3 なら
# 先頭は ZF98304 で、`ZF98304:Z1` (Z1 はブロック内のオフセット) と書きます。
#
# **基点をリテラルで書くので Z は 16 ビットのままで足ります。** オフセットは
# 0 から `fixed_instance_size * instances` までなので Z に載り、バンクを
# 切り替える必要がありません。
#
# 以前は `FRSET(n)` でバンクを選び、FM0-32767 で指していました。**KV-X500 には
# バンクを選ぶ手立てが無く**、機種ごとに違うバンク (KV-5000 はバンク 3、
# KV-X500 はバンク 0) を使うことになっていました。相対指定にしたことで
# **どちらも同じ ZF を使い**、`FRSET` も要らなくなりました
# (両機種の実機で確認済み。doc/architecture.md)。
#
# アドレスは生成される vm_core.kvs に定数として焼き込まれます。設定を変えたら
# `rake vm_core` で再生成し、KV Studio に取り込み直す必要があります。

require "yaml"
require_relative "vm_constants"

module FaRuby
  # メモリ配置が不正な場合に発生
  class LayoutError < StandardError; end

  class MemoryLayout
    include VmConstants

    # VM 状態領域のワード数 (将来の追加に備えて余裕を持たせている)
    #
    # **必ず SLOT_WORDS の倍数にします。** この後ろに並ぶレジスタ領域から
    # 先はすべて値スロットで、三菱は `VMSLOT[添字]` の配列で指します。添字は
    # 「ブロック先頭からのワード数 / SLOT_WORDS」で求めるため、4 の倍数から
    # ずれると指す先が手前のスロットに落ちます。KV はアドレスで直に指すので
    # 気づけません (実機で 1 度やりました。doc/melsec.md)。
    VM_STATE_WORDS = 76

    # --- 固定領域 ---
    #
    # **どのバンクの先頭を基点にするかが機種ごとの設定です** (`memory.fixed_bank`)。
    # 1 バンク 32768 ワードで n = 0-3。キーエンスはラダーと離しておけるバンク 3 を
    # 使い、`ZF98304` を基点に相対で指します。**三菱の ZR にバンクは無い**ので
    # 0 です (doc/melsec.md)。
    FIXED_BANK_SIZE = 32_768
    FIXED_BANK      = 3   # 既定 (キーエンス)

    # 固定領域に使うデバイス名。既定はキーエンス。三菱は ZR
    #
    # **スクリプトとホストで同じ名前・同じアドレスです。** バンクを切り替えず
    # 基点からの相対で指すため、食い違う余地がありません。
    FIXED_DEVICE_NAME = "ZF"

    # ブロック内のオフセットの上限。**インデックスレジスタ Z は 16 ビット**
    MAX_FIXED_OFFSET = 65_535

    # IREP テーブル 1 エントリのワード数
    #   +0 バイトコード先頭 / +1 バイトコード長 / +2 定数プール先頭
    #   +3 シンボル表先頭   / +4 nregs          / +5-7 予備
    #
    # 位置はいずれも固定領域の先頭からのオフセット。16 ビットなので Z に載る。
    IREP_TABLE_STRIDE  = 8
    IREP_BYTECODE      = 0
    IREP_BYTECODE_LEN  = 1
    IREP_POOL          = 2
    IREP_SYMBOLS       = 3
    IREP_NREGS         = 4
    # 最初の子 irep の番号。irep は階層ごとに並べてあり同じ親の子が連続するため、
    # OP_METHOD のオペランド (親から見た子の番号) を足せば通し番号になる
    IREP_FIRST_CHILD   = 5

    # 呼び出しフレーム 1 個のワード数
    #
    #   +0 戻り先 PC        呼び出し元へ戻る位置
    #   +1 戻り先 irep
    #   +2 戻り先レジスタ窓  呼び出し元の窓
    #   +3 自分のレジスタ窓  OP_GETUPVAR がここを見る
    #   +4 定義元フレーム    上位の変数を辿る鎖。ブロック用
    #   +5 種別             通常の呼び出しか反復か
    #   +6,+7 反復の現在値   32ビット。times / upto がブロックへ渡す値
    #   +8,+9 反復の上限     32ビット。この値まで繰り返す (含む)
    FRAME_WORDS        = 10
    FRAME_RETURN_PC    = 0
    FRAME_RETURN_IREP  = 1
    FRAME_RETURN_BASE  = 2
    FRAME_OWN_BASE     = 3
    FRAME_OUTER        = 4
    FRAME_KIND         = 5
    FRAME_INDEX        = 6
    FRAME_LIMIT        = 8

    # フレームの種別
    #
    # 【重要】並び順に意味があります。FRAME_KIND_ITERATE 以上が「反復中」で、
    # 判定を 1 比較で済ませています。並べ替えないでください。
    FRAME_KIND_CALL     = 0   # 通常のメソッド呼び出し
    FRAME_KIND_ITERATE  = 1   # 反復。ブロックに渡すのは添字 (times / upto)
    FRAME_KIND_EACH     = 2   # 反復。ブロックに渡すのは要素 (a.each)
    FRAME_KIND_HASH_EACH = 3  # 反復。ブロックに渡すのは鍵と値 (h.each)
    # 反復。**上限が無く、ブロックには何も渡さない** (loop)
    #
    # 上限を 2147483647 にして普通の反復にする手もありましたが、何日か
    # 回すと終わってしまい、年単位で動く PLC に合いません。`break` でしか
    # 終わらないので、上限の比較を飛ばす種別を持たせます。
    FRAME_KIND_LOOP     = 4
    # `new` が initialize を呼ぶときのフレーム
    #
    # **戻り値を写しません。** ふつうの OP_RETURN は呼ばれた側の R[a] を
    # R[0] (呼んだ側の R[a]) へ写しますが、それでは initialize の戻り値が
    # 確保したオブジェクトを上書きします。反復のフレームと同じ扱いで、
    # R[0] に残ったオブジェクトがそのまま呼び出しの値になります。
    #
    # **反復の判定 (FRAME_KIND_ITERATE 以上) に入らないよう 0 の側に
    # 置けません。** 1 比較で済ませている並びを崩さないため、反復の後ろに
    # 置いて「反復かつ上限なし」の経路から外す判定を 1 つ足しています。
    FRAME_KIND_NEW      = 5
    # any? / all? / none? の反復
    #
    # **渡す値は each と同じ**で、レシーバが配列なら要素、ハッシュなら鍵と値
    # です。種別を見ずに **R[0] (レシーバ) の型タグで決めます** — 反復の間
    # R[0] にはレシーバが残っているので、新しい場所を要りません。
    #
    # 種別が持っているのは「ブロックの値をどう使うか」だけです。
    #   ANY   真で止まって true、尽きたら false
    #   ALL   偽で止まって false、尽きたら true
    #   NONE  真で止まって false、尽きたら true
    #
    # **FRAME_KIND_ANY 以上が「ブロックの値を見る反復」**です。判定を
    # 1 比較で済ませているので、間に別の種別を挟まないでください。
    FRAME_KIND_ANY      = 6
    FRAME_KIND_ALL      = 7
    FRAME_KIND_NONE     = 8
    # `Array.new(8) { |i| }`。**ブロックの値を要素へ書く反復**
    #
    # **渡すのは添字です** (times と同じ)。R[0] には確保した配列が入って
    # いて、それがそのまま呼び出しの値になります。
    #
    # **述語の判定は ANY-NONE の範囲で見ます。** この種別もブロックの値を
    # 見ますが使い方が違うので、「ANY 以上」だけでは `none?` と同じ扱いに
    # なります (i8080 で実際にそうなり、1 回目で打ち切りました)。
    # 渡す値の方は「添字か要素か」を種別で見分けます。
    FRAME_KIND_ARRAY_FILL = 9

    # メソッド番号 => 反復フレームの種別
    PREDICATE_FRAME_KINDS = {
      METHOD_ANY_P  => FRAME_KIND_ANY,
      METHOD_ALL_P  => FRAME_KIND_ALL,
      METHOD_NONE_P => FRAME_KIND_NONE,
    }.freeze

    # 種別 => 生成コードのコメントに使う名前
    FRAME_KIND_NAMES = {
      FRAME_KIND_ANY  => "any?",
      FRAME_KIND_ALL  => "all?",
      FRAME_KIND_NONE => "none?",
    }.freeze

    # 種別 => [真で止めるか, 止まったときの値]
    #
    # **尽きたときの値はその逆**です。3 つとも「止まったときの値」と
    # 「尽きたときの値」が反対なので、片方だけ持てば足ります。
    # 生成コードもシミュレータも i8080 のテストもこの表から作ります。
    PREDICATE_RULES = {
      FRAME_KIND_ANY  => [true,  true],
      FRAME_KIND_ALL  => [false, false],
      FRAME_KIND_NONE => [true,  false],
    }.freeze

    # 配列プール 1 スロットの見出し
    #
    #   +0 要素数
    #   +1~+3 予備
    #   +4~ 要素 (値スロット 4 ワード/要素)
    #
    # 要素をレジスタや定数プールと同じ 4 ワードにするのは、既存の値の
    # 読み書きをそのまま使えるようにするためです。3 ワードに詰めると
    # 1 要素あたり 1 ワード浮きますが、専用の読み書きが要ります。
    #
    # 全スロットが同じ容量です。可変長にすると空き管理が要り、
    # 断片化の面倒を PLC に持ち込むことになります。
    #
    # **見出しは 4 ワードです。** 要素が 4 ワードなので、見出しを 2 に
    # すると要素が 4 の倍数の位置から始まりません。KV はデバイスを
    # ワード単位で指すので気になりませんが、三菱は 4 ワードの構造体を
    # 並べた配列で指すため、境界に載らないと 1 要素ぶんずれます
    # (実機で 2 ワード手前に書かれました)。
    #
    # 同じ理由でスロットの大きさも 4 の倍数になります (4 + 12 × 4 = 52)。
    ARRAY_HEADER_WORDS = 4
    ARRAY_LENGTH       = 0
    # オブジェクトはこの見出しにクラス番号を入れ、値スロットを
    # インスタンス変数に使う。**配列の要素数と同じ位置**だが、型タグで
    # 経路が分かれるので混ざらない
    OBJECT_CLASS       = 0

    # 見出しの予備ワードに置く回収 (GC) の印
    #
    # **ビットマップを持たないのはスロットが 32 個あるからです。** 16 ビット
    # 1 ワードに入らず、VM 状態の空きは +59 の 1 ワードだけです。見出しには
    # 予備が 3 ワードあるので、そこに置きます (doc/gc.md)。
    #
    # **印には到達したときの型タグを入れます。** スロット自身は自分の型を
    # 持っていないため (+0 は要素数)、これが無いと中身の読み方が決まりません。
    # 文字列の中身を値スロットとして読むと、バイト列を番号と見て無関係な
    # スロットをマークします。
    SLOT_MARK          = 1   # 0 = 未到達、それ以外は到達したときの型タグ
    SLOT_SCANNED       = 2   # 中身を走査したか (伝播の打ち切り判定)

    # --- GC の作業領域 (配列プールの後ろ) ---
    #
    # **予備から 12 ワード取ります。** VM 状態 (72 ワード) を広げると後ろの
    # 領域が全部ずれて 4 機種とも配置の作り直しになるので、末尾に足して
    # 既存のアドレスを動かしません。1 インスタンスは 4000 ワードのままです。
    #
    # **12 ワードは全部使っています** (2026-11-28 に空き表のしおりで埋まった)。
    # もう 1 つ要るときは `GC_WORK_WORDS` を増やします — 後ろは予備なので
    # 既存のアドレスは動きません。

    #
    # **インデックスレジスタではなくデバイスのワードに置きます。** 確保の
    # 場所ごとに空いている Z が違い、共通の手順にできないためです。`FOR` の
    # ループ変数はデバイスでもよいので、走査はここだけで足ります。文字列の
    # 作業場所を VM 状態に置いてあるのと同じ事情です。
    GC_WORK_WORDS = 12

    GC_SLOT     = 0   # 走査中のスロット番号 (FOR のループ変数)
    # **これから使うスロット。** 回収で返ってきたものか、順に渡した ARRAY_SP
    #
    # `max_arrays` が「無い」の印です。65535 にしないのは、三菱のワードが
    # 符号付き (INT) で入らないためです。
    GC_FOUND    = 1
    GC_TAG      = 2   # 走査中の型タグ。見出しの印にそのまま入れる
    # 確保してからレジスタへ書くまでのスロット + 1 (0 = なし)
    #
    # **1 つの命令で 2 つ確保するところで要ります** (ハッシュ)。1 つめは
    # まだどのレジスタからも届かないので、ルート走査では見つかりません。
    # 使うのは `new_hash` を 2 回確保に直すときです。
    GC_PINNED   = 3
    GC_CHANGED  = 4   # 伝播で印が増えたか (到達性を辿るとき)
    # 借りたインデックスレジスタの退避先
    #
    # **確保の場所ごとに空いている Z が違います。** 走査にはアドレスを載せる
    # Z が 2 本要るので、借りて返します (文字列が Z3 を借りるのと同じ手)。
    GC_SAVED_Z6 = 5
    GC_SAVED_Z7 = 6
    # --- 到達性の伝播で使う ---
    GC_PASS   = 7    # 何周目か。最悪 max_arrays 周で止まる
    # 走査中のスロットの見出しのアドレス
    #
    # **Z には置けません。** 中身から印を付けるときに Z を使うので、
    # 走査しているスロットのアドレスが壊れます。
    GC_HEADER = 8
    GC_ELEM   = 9    # 中身を見るときの要素番号
    GC_LIMIT  = 10   # その要素番号の上限
    # --- 空き表のしおり ---
    #
    # **走査のあと、印の付かなかった枠を順に配ります。** 次に見る枠の番号で、
    # `max_arrays` 以上は「空き表は空 = 走査してから配れ」の印です。
    #
    # **これが無いと確保のたびに全走査が乗ります。** `ARRAY_SP` は一度上限に
    # 届くと戻らないためです (実機で 1 スキャンが 5-10 倍。doc/gc.md)。
    #
    # **配った枠に印は立てません。** 印は到達したときの型タグなので、
    # 「配り済み」を表す値がありません。しおりは戻らないので、これだけで
    # 二度配りは起きません (i8080 は印も立てています)。
    GC_CURSOR = 11

    # 「フレームが無い」を表す番号。トップレベルで定義されたブロックの定義元
    #
    # レジスタ窓はレジスタ領域の先頭になる。実在するフレーム番号
    # (0 から max_frames - 1) と重ならない値を使う。
    FRAME_NONE = 0xFFFF

    # VM 状態領域内のオフセット
    OFFSET_PC              = 0
    OFFSET_STATUS          = 1
    OFFSET_ERROR           = 2
    OFFSET_STEP_COUNT      = 3   # 32ビット (2ワード)
    OFFSET_STEPS_PER_CYCLE = 5
    OFFSET_CURRENT_OPCODE  = 6
    OFFSET_OPERAND_A       = 7
    OFFSET_OPERAND_B       = 8
    OFFSET_OPERAND_C       = 9
    OFFSET_BYTECODE_LEN    = 10
    OFFSET_NREGS           = 11
    OFFSET_NLOCALS         = 12
    OFFSET_RESET_REQ       = 13
    OFFSET_NUM_SYMBOLS     = 14
    # 32ビット合成スクラッチ (下位・上位の2ワード)
    # KV スクリプトの EM はサフィックス無しだと16ビット符号なしのため、
    # 負値や 65535 超の即値は一旦ここへ置いてから .L で読む
    OFFSET_TEMP32          = 16
    # 2つ目の32ビットスクラッチ。除算の切り下げ補正で余りを置く
    OFFSET_TEMP32_B        = 18
    OFFSET_LOOP_COUNTER    = 20  # FOR ループのカウンタ
    # インデックスレジスタ (Z) の退避先
    #
    # faRuby は Z を作業用に書き換えるため、そのままではラダーが使っている
    # Z の値を壊す。退避し復元することで、faRuby の実行前後で Z の内容が
    # 変わらないようにする。退避は1スキャンにつき1回だけで、命令ごとの
    # 負荷は増えない。
    #
    # 全インスタンスで共有する。退避・復元はインスタンスループの外側で
    # 1回だけ行うため、置き場所はインスタンス0のブロック内で足りる。
    # 他のインスタンスの同じ位置は未使用のまま残る (8ワード)。
    # **21 から 9 ワード (Z1-Z9) です。** 1 ワードではありません
    OFFSET_Z_SAVE          = 21
    Z_SAVE_WORDS           = 9

    # --- 実行中の irep (30 以降) ---
    #
    # irep が複数になったため、命令フェッチ・定数プール・シンボル表の位置は
    # 定数ではなく「実行中の irep のもの」になります。命令ごとに IREP テーブルを
    # 引くとスキャンタイムが延びるため、切り替え時にここへ写して使います。
    # 固定領域の位置 (CUR_*) は FM の絶対アドレス。可変領域の位置 (REG_BASE) は
    # ブロック先頭からのオフセットで、生成コードが Z9 を足す。
    # initialize の名前 ID (ホストが load で書く。無ければ 0)
    #
    # `new` は「そのクラスの initialize」を引く必要がありますが、名前の
    # ID はホストが出会った順に振るので定数になりません。**load のときに
    # 1 ワード書いておけば、VM は読むだけで済みます。**
    #
    # **最初 27 に置いて実機で消えました。** Z の退避は 21 から **9 ワード**
    # (Z1-Z9) なので 21-29 が埋まっていて、毎スキャン Z7 が上書きして
    # いました。空きを探すときは幅のあるものを数え落とさないこと
    # (test_memory_layout.rb が重なりを見ています)。
    OFFSET_INIT_METHOD_ID  = 15

    OFFSET_CUR_IREP        = 30
    OFFSET_FRAME_SP        = 31  # 呼び出しフレームの段数 (0 = トップレベル)
    OFFSET_REG_BASE        = 32  # レジスタ窓の先頭 (ブロック内オフセット)
    OFFSET_CUR_BYTECODE    = 33
    OFFSET_CUR_POOL        = 34
    OFFSET_CUR_SYMBOLS     = 35
    OFFSET_NUM_IREPS       = 36
    # 呼び出し中の実引数の数。OP_SSEND が置き、OP_ENTER が定義と突き合わせる
    OFFSET_CALL_ARGC       = 37
    # このインスタンスの IREP テーブル先頭 (FM の絶対アドレス)
    #
    # 固定領域はインスタンスごとに位置が違い、Z9 (可変ブロックの先頭) からは
    # 割り算なしに求められないため、読み込み時にここへ書いておく。
    OFFSET_IREP_TABLE      = 38
    # 次に渡す配列スロットの番号。順に渡して返さないため、これが
    # max_arrays に達したら領域が足りない (回収は行わない)
    OFFSET_ARRAY_SP        = 39
    # ソースの文字コード (ENCODING_*)。文字数を数えるときの切れ目に使う。
    # バイト列は変換しないため、これ以外の用途は無い
    OFFSET_STR_ENCODING    = 40
    # 固定長でデバイスへ書いたときの余りを埋めるバイト (FARUBY_STR_FILL)
    OFFSET_STR_FILL        = 41
    # 文字列の作業用 4 ワード
    #
    # 中身を比べたり継ぎ足したりするときの作業場所です。**インデックス
    # レジスタではなくここを使う**のは、呼ぶ側 (OP_EQ・!=・ハッシュの鍵) で
    # Z の空きが違い、共通の手順にできないためです。FOR のループ変数は
    # デバイスでもよいので、Z はアドレスの計算 1 本だけで足ります。
    OFFSET_STR_INDEX       = 42
    OFFSET_STR_FLAG        = 43
    OFFSET_STR_TEMP        = 44
    OFFSET_STR_LIMIT       = 45
    # 借りた Z3 の退避先。OP_SETIDX は Z3 に書き込む値を載せている
    OFFSET_STR_SAVED_Z     = 46
    # 文字の切れ目を数えるときの作業用 5 ワード
    #
    # `length` は**文字数**を返します (`"あ".length` は Ruby では 1)。
    # バイト列を先頭から 1 回なめて切れ目を数えます。同じ走査で `s[i]` の
    # バイト位置も求まるので、両方をこの 5 ワードで済ませています。
    OFFSET_STR_COUNT       = 47   # 数えた文字数
    OFFSET_STR_SKIP        = 48   # Shift_JIS の後続バイトの印
    OFFSET_STR_TARGET      = 49   # 探している文字の番号 (-1 なら数えるだけ)
    OFFSET_STR_FOUND       = 50   # 見つけた文字の先頭バイト
    OFFSET_STR_FOUND_END   = 51   # その次の文字の先頭バイト

    # ラダーの FOR に渡す回数
    #
    # **KV Studio はスクリプト 1 本あたりの文字数と、対のない LABEL / CJ /
    # GOTO の数に上限があります。** 命令を増やすと 1 本に収まらなくなるため、
    # 群ごとに別のスクリプトへ分け、2 つのループをラダーへ出しました。
    #
    # ラダーの FOR は回数しか指定できず、途中で BREAK もできません。回数を
    # ここに置き、スクリプト側で決めます。**走らないインスタンスは 0 を
    # 入れて内側のループごと飛ばします。**
    #
    # Z の退避先と同じく、インスタンスループの外から読むため絶対アドレスで
    # 指します。置き場所はインスタンス 0 のブロック内で足ります。
    OFFSET_LADDER_INSTANCES = 52  # 外側 (インスタンス) の回数
    OFFSET_LADDER_STEPS     = 53  # 内側 (ステップ) の回数

    # 振り分け用のオペコード番号
    #
    # CURRENT_OPCODE の写しですが、**担当の群が実行したら空き番号で潰します。**
    # 群のスクリプトはラダーの FOR の中で順に必ず呼ばれるため、そのままだと
    # 後ろの群も自分の担当かどうかを上下 2 回比べることになります。潰して
    # おけば、どの群も上限との比較 1 回で済みます。
    #
    # CURRENT_OPCODE 自体を潰さないのは、群の中の連なりが番号を見るためと、
    # 止まったときに何の命令だったかを残すためです。
    OFFSET_DISPATCH         = 54

    # レジスタ窓の先頭をスロット単位で持つ写し
    #
    # **添字でスロットを指す機種のためのものです。** REG_BASE はワード単位
    # なので、4 で割らないと添字になりません。命令ごとに 1 回だけ割って
    # ここに置き、レジスタを触るたびの割り算を避けます。
    # KV は Z にアドレスを組み立てるので使いません。
    OFFSET_REG_SLOT         = 55

    # 経過時間 (ミリ秒)。**単調増加で、止めも巻き戻しもしません**
    #
    # 生成スクリプトがスキャンごとにクロックパルスの立ち上がりを数え、1 回に
    # つきパルスの周期ぶんのミリ秒を足します。Ruby からは `$FARUBY_TICKS` で
    # 読み、`いま - 覚えた値` の差で時間を判断します。
    #
    # **32 ビットで一周しても差は正しく出ます。** 2 の補数の引き算がそのまま
    # 経過ミリ秒になるためで、約 24.8 日ごとの一周を気にせず書けます。
    # ただし差が 2^31 ミリ秒を超えるほど間を空けると意味を失います。
    #
    # **インスタンスをまたいで 1 つです。** 時間は VM ごとに違うものでは
    # ないので、インスタンス 0 のブロックに置いて絶対アドレスで指します
    # (LADDER_INSTANCES と同じ扱い)。
    OFFSET_TICKS            = 56  # 32ビット (2ワード)

    # クロックパルスの前回の状態。立ち上がりだけを数えるために要ります
    OFFSET_TICK_PREV        = 58

    # any? / all? / none? で反復を打ち切るかどうかの旗 (0 = 続ける)
    #
    # **1 つの命令の中でしか生きません。** OP_RETURN が書いてその場で読み、
    # 次の命令へは持ち越しません。入れ子の `any?` でも 1 ワードで足ります。
    #
    # 置き場が +59 なのは、**ここに値スロットを置けない**からです (後ろの
    # クロックが SLOT_WORDS の倍数に揃っていないといけない)。1 ワードの
    # 旗ならちょうど収まります。
    OFFSET_PRED_STOP        = 59

    # クロックパルスそのものを持つ値スロット (1 つ 4 ワード)
    #
    # **真偽値として読めるように、値スロットの形で置きます。** 生成スクリプトが
    # スキャンごとにタグへ `TT_TRUE` / `TT_FALSE` を書き、Ruby からは汎用
    # グローバルと同じ経路で読みます。`OP_GETGV` の振り分けに枝を足さずに
    # 真偽値を返せるのはこのためです。
    #
    # 1 / 0 の整数で持つ手もありましたが、**Ruby では 0 も真**なので
    # `if $FARUBY_CLOCK_1S` が常に成り立ってしまいます。
    #
    # **先頭は SLOT_WORDS の倍数に置きます。** 三菱は値スロットを
    # `VMSLOT[添字]` の配列で指し、添字を「ワード数 / SLOT_WORDS」で求めます。
    # ずれていると手前のスロットを読み、タグが別のワードになります。+59 に
    # 置いたときは 10ms の値ワードをタグとして読み、常に偽になりました
    # (実機で確認)。**+59 は値スロットを置けないので 1 ワードの旗に使います**
    # (PRED_STOP)。
    OFFSET_CLOCK_10MS       = 60  # 値スロット (60-63)
    OFFSET_CLOCK_100MS      = 64  # 値スロット (64-67)
    OFFSET_CLOCK_1S         = 68  # 値スロット (68-71)

    # `OP_EXT2` の旗 (0 = 次の命令のオペランド b は 1 バイト)
    #
    # **mruby は b が 255 を超えると前置命令 `OP_EXT2` を出します** (実測:
    # 256 個目の名前から)。旗を立てた次の命令だけ b を 2 バイトで読みます。
    # 取り込みが読み終わったところで落とすので、持ち越しません。
    #
    # **VM 状態は SLOT_WORDS の倍数で終わらせます。** 次に来るレジスタ
    # スタックは値スロットの配列で、三菱は添字を「ワード数 / SLOT_WORDS」で
    # 求めるためです。1 ワードだけ足すと 73 になってずれるので、72-75 の
    # 4 ワードを取り、3 ワードは次の旗のために空けておきます
    OFFSET_EXT2             = 72

    # 周期 (ミリ秒) => VM 状態の中の位置
    #
    # **周期が鍵です。** 方言 (dialect) が機種ごとのデバイス番号を同じ鍵で
    # 返すので、どの機種でも同じ並びになります。
    CLOCK_OFFSETS = { 10 => OFFSET_CLOCK_10MS, 100 => OFFSET_CLOCK_100MS,
                      1000 => OFFSET_CLOCK_1S }.freeze

    DEFAULTS = {
      "device" => "EM", "base" => 0, "instances" => 1, "align" => 1000,
      "fixed_base" => 0, "fixed_align" => 1000, "fixed_bank" => FIXED_BANK,
      "fixed_device" => FIXED_DEVICE_NAME,
      "max_regs" => 80, "max_bytecode" => 5500,
      "max_pool" => 150, "max_symbols" => 300, "max_globals" => 300,
      "max_ireps" => 16, "max_frames" => 16, "max_methods" => 32,
      "max_classes" => 8,
      "max_arrays" => 32, "max_array_len" => 12,
      "max_string_words" => 500,
    }.freeze

    attr_reader :device_name, :base, :instances, :instance_index, :align,
                :fixed_base, :fixed_align, :fixed_bank,
                :max_regs, :max_bytecode, :max_pool, :max_symbols, :max_globals,
                :max_ireps, :max_frames, :max_methods, :max_classes,
                :max_arrays, :max_array_len,
                :max_string_words

    # faruby_default.yml だけから作った配置 (既定の機種のもの)
    #
    # 利用者の faruby.yml を読まないため、環境によらず同じ結果になります。
    # 生成物のバイト一致検証やテストはこちらを使います。
    #
    # **配置は機種ごとに持ちます。** ここが見るのは `plc.model` の機種の欄です。
    # 別の機種の配置は Config#for_model から取ります。
    def self.default
      @default ||= begin
        path = File.expand_path("../faruby_default.yml", __dir__)
        data = (File.exist?(path) ? YAML.load_file(path) : {}) || {}
        from_config(data.dig("models", data.dig("plc", "model"), "memory") || {})
      end
    end

    # 設定ハッシュ (文字列キー) から生成する
    def self.from_config(config)
      c = DEFAULTS.merge(config.transform_keys(&:to_s).compact)
      new(
        device_name: c["device"], base: c["base"], instances: c["instances"],
        align: c["align"], max_regs: c["max_regs"], max_bytecode: c["max_bytecode"],
        max_pool: c["max_pool"], max_symbols: c["max_symbols"],
        max_globals: c["max_globals"], max_ireps: c["max_ireps"],
        max_frames: c["max_frames"], max_methods: c["max_methods"],
        max_classes: c["max_classes"],
        max_arrays: c["max_arrays"], max_array_len: c["max_array_len"],
        max_string_words: c["max_string_words"],
        fixed_base: c["fixed_base"], fixed_align: c["fixed_align"],
        fixed_bank: c["fixed_bank"],
        fixed_device_name: c["fixed_device"]
      )
    end

    def initialize(device_name: "EM", base: 0, instances: 1, instance_index: 0,
                   align: 1000, max_regs: 80, max_bytecode: 5500,
                   max_pool: 150, max_symbols: 100, max_globals: 100,
                   max_ireps: 16, max_frames: 16, max_methods: 32, max_classes: 8,
                   max_arrays: 16, max_array_len: 12, max_string_words: 500,
                   fixed_base: 0, fixed_align: 1000, fixed_bank: FIXED_BANK,
                   fixed_device_name: FIXED_DEVICE_NAME)
      @device_name    = device_name
      @base           = Integer(base)
      @instances      = Integer(instances)
      @instance_index = Integer(instance_index)
      @align          = Integer(align)
      @fixed_base     = Integer(fixed_base)
      @fixed_align    = Integer(fixed_align)
      @fixed_bank     = Integer(fixed_bank)
      @fixed_device_name = fixed_device_name || FIXED_DEVICE_NAME
      @max_regs       = Integer(max_regs)
      @max_bytecode   = Integer(max_bytecode)
      @max_pool       = Integer(max_pool)
      @max_symbols    = Integer(max_symbols)
      @max_globals    = Integer(max_globals)
      @max_ireps      = Integer(max_ireps)
      @max_frames     = Integer(max_frames)
      @max_methods    = Integer(max_methods)
      @max_classes    = Integer(max_classes)
      @max_arrays     = Integer(max_arrays)
      @max_array_len  = Integer(max_array_len)
      @max_string_words = Integer(max_string_words)
      validate!
    end

    # 指定インスタンスの配置を返す
    def for_instance(index)
      raise LayoutError, "インスタンス番号が範囲外です (#{index} / #{instances})" unless index.between?(0, instances - 1)

      self.class.new(
        device_name: device_name, base: base, instances: instances, instance_index: index,
        align: align, max_regs: max_regs, max_bytecode: max_bytecode,
        max_pool: max_pool, max_symbols: max_symbols, max_globals: max_globals,
        max_ireps: max_ireps, max_frames: max_frames, max_methods: max_methods,
        max_classes: max_classes,
        max_arrays: max_arrays, max_array_len: max_array_len,
        max_string_words: max_string_words,
        fixed_base: fixed_base, fixed_align: fixed_align, fixed_bank: fixed_bank,
        fixed_device_name: fixed_device_name
      )
    end

    # --- 領域の先頭アドレス ---
    #
    # 可変領域 (EM) はブロック先頭 origin から、固定領域 (FM) は fixed_origin から。

    # このインスタンスの可変ブロック先頭
    def origin = base + instance_index * instance_size

    def vm_state_base       = origin
    def reg_file_base       = vm_state_base + VM_STATE_WORDS
    def frame_stack_base    = reg_file_base + max_regs * SLOT_WORDS
    def method_table_base   = frame_stack_base + max_frames * FRAME_WORDS
    def general_global_base = method_table_base + method_table_words
    def array_pool_base     = general_global_base + max_globals * SLOT_WORDS

    # 配列スロット 1 個のワード数。全スロット同じ
    def array_slot_words = ARRAY_HEADER_WORDS + max_array_len * SLOT_WORDS

    # 配列プール全体のワード数
    def array_pool_words = max_arrays * array_slot_words

    # GC の作業領域。**プールの後ろ、予備から取る**
    def gc_work_base = array_pool_base + array_pool_words

    def gc_work_addr(offset) = gc_work_base + offset

    def gc_slot_addr     = gc_work_addr(GC_SLOT)
    def gc_found_addr    = gc_work_addr(GC_FOUND)
    def gc_tag_addr      = gc_work_addr(GC_TAG)
    def gc_pinned_addr   = gc_work_addr(GC_PINNED)
    def gc_changed_addr  = gc_work_addr(GC_CHANGED)
    def gc_saved_z6_addr = gc_work_addr(GC_SAVED_Z6)
    def gc_saved_z7_addr = gc_work_addr(GC_SAVED_Z7)
    def gc_pass_addr     = gc_work_addr(GC_PASS)
    def gc_header_addr   = gc_work_addr(GC_HEADER)
    def gc_elem_addr     = gc_work_addr(GC_ELEM)
    def gc_limit_addr    = gc_work_addr(GC_LIMIT)
    def gc_cursor_addr   = gc_work_addr(GC_CURSOR)

    # スロットの見出しの中の印のアドレス
    def slot_mark_addr(index)    = array_slot_addr(index) + SLOT_MARK
    def slot_scanned_addr(index) = array_slot_addr(index) + SLOT_SCANNED

    # このインスタンスの固定ブロック先頭 (FM の絶対アドレス)
    def fixed_origin = fixed_base + instance_index * fixed_instance_size

    def irep_table_base   = fixed_origin
    def bytecode_base     = irep_table_base + max_ireps * IREP_TABLE_STRIDE
    def pool_base         = bytecode_base + max_bytecode
    def device_table_base = pool_base + max_pool * SLOT_WORDS

    # 文字列定数の置き場所 (FM)
    #
    # 値スロットは 4 ワードなので文字列そのものは入りません。バイトコードと
    # 同じように領域を分け合い、値スロットには位置と長さだけを入れます。
    # **1 ワードに 2 バイト、先の文字が上位バイト**です。EM 側の並びと同じに
    # してあるので、OP_STRING はワード単位で写すだけで済みます。
    def string_pool_base = device_table_base + max_symbols * DEVICE_TABLE_STRIDE

    def string_addr(offset) = string_pool_base + offset

    # クラス表 (FM)
    #
    # **クラス番号 => その特異クラスの番号**です。`def self.limit` は
    # `OP_SCLASS` で特異クラスに切り替えてから定義するので、呼ぶ側も
    # 「このクラスのクラスメソッドはどの行か」を知る必要があります。
    # ホストがコンパイル時に埋め、VM は読むだけです。0 は「クラス
    # メソッドが無い」です (クラス番号は 1 から。0 行目は main)。
    def class_table_base = string_pool_base + max_string_words
    def class_table_addr(class_number) = class_table_base + class_number

    # 固定ブロック先頭からのオフセット
    #
    # 固定領域はインスタンスごとに位置が違い、生成コードは Z9 から求められない
    # ため、先頭を VM 状態 (IREP_TABLE) から引いてこれを足します。
    def fixed_offset_of(addr) = addr - fixed_origin

    # 文字列 1 つの上限 (バイト)
    #
    # 配列プールのスロットを 1 つ使い、見出しを除いた残りに 2 バイトずつ
    # 詰めます。またがる形は作らないので、これを超える文字列は作れません。
    def max_string_bytes = (array_slot_words - ARRAY_HEADER_WORDS) * 2

    # スロット内の i ワード目 (文字列は値スロットではなく生のワード列)
    def string_word_addr(slot, index) = array_slot_addr(slot) + ARRAY_HEADER_WORDS + index

    # --- 固定領域を指すときの基点 ---
    #
    # **配置は 0 を基点に計算し、指すときだけバンクの先頭を足します。**
    # スクリプトもホストも同じアドレスになるため、食い違う余地がありません。
    # 基点はリテラルで書くので、Z に載るのはオフセットだけです。
    def fixed_host_base = fixed_bank * FIXED_BANK_SIZE
    def fixed_host_addr(offset) = fixed_host_base + offset
    attr_reader :fixed_device_name

    # ホストから見た名前。スクリプトと同じ
    def fixed_host_device = fixed_device_name

    # 可変領域の合計 (パディングを含まない)
    def content_size
      VM_STATE_WORDS + max_regs * SLOT_WORDS + max_frames * FRAME_WORDS +
        method_table_words + max_globals * SLOT_WORDS + array_pool_words +
        GC_WORK_WORDS
    end

    # 固定領域の合計 (パディングを含まない)
    def fixed_content_size
      max_ireps * IREP_TABLE_STRIDE + max_bytecode +
        max_pool * SLOT_WORDS + max_symbols * DEVICE_TABLE_STRIDE +
        max_string_words + max_classes
    end

    # 1インスタンスが占有するワード数
    #
    # align の倍数に切り上げる。開始・終了アドレスが区切りの良い値になり、
    # 複数インスタンスの場合も各ブロックが丸い境界に載る。
    def instance_size       = round_up(content_size, align)
    def fixed_instance_size = round_up(fixed_content_size, fixed_align)

    # 切り上げによって生じた未使用ワード数
    def padding       = instance_size - content_size
    def fixed_padding = fixed_instance_size - fixed_content_size

    # 全インスタンスが占有するワード数
    def total_words       = instance_size * instances
    def fixed_total_words = fixed_instance_size * instances

    # faRuby が使用する最後のアドレス (全インスタンス)
    def last_addr       = base + total_words - 1
    def fixed_last_addr = fixed_base + fixed_total_words - 1

    # このインスタンスのブロックの最後のアドレス
    def block_last_addr = origin + instance_size - 1

    # --- VM 状態のアドレス ---

    def pc_addr              = vm_state_base + OFFSET_PC
    def status_addr          = vm_state_base + OFFSET_STATUS
    def error_addr           = vm_state_base + OFFSET_ERROR
    def step_count_addr      = vm_state_base + OFFSET_STEP_COUNT
    def steps_per_cycle_addr = vm_state_base + OFFSET_STEPS_PER_CYCLE
    def current_opcode_addr  = vm_state_base + OFFSET_CURRENT_OPCODE
    def operand_a_addr       = vm_state_base + OFFSET_OPERAND_A
    def operand_b_addr       = vm_state_base + OFFSET_OPERAND_B
    def operand_c_addr       = vm_state_base + OFFSET_OPERAND_C
    def bytecode_len_addr    = vm_state_base + OFFSET_BYTECODE_LEN
    def nregs_addr           = vm_state_base + OFFSET_NREGS
    def nlocals_addr         = vm_state_base + OFFSET_NLOCALS
    def reset_req_addr       = vm_state_base + OFFSET_RESET_REQ
    def num_symbols_addr     = vm_state_base + OFFSET_NUM_SYMBOLS
    def temp32_addr          = vm_state_base + OFFSET_TEMP32
    def temp32_b_addr        = vm_state_base + OFFSET_TEMP32_B
    def loop_counter_addr    = vm_state_base + OFFSET_LOOP_COUNTER
    def cur_irep_addr        = vm_state_base + OFFSET_CUR_IREP
    def frame_sp_addr        = vm_state_base + OFFSET_FRAME_SP
    def reg_base_addr        = vm_state_base + OFFSET_REG_BASE
    def cur_bytecode_addr    = vm_state_base + OFFSET_CUR_BYTECODE
    def cur_pool_addr        = vm_state_base + OFFSET_CUR_POOL
    def cur_symbols_addr     = vm_state_base + OFFSET_CUR_SYMBOLS
    def num_ireps_addr       = vm_state_base + OFFSET_NUM_IREPS
    def call_argc_addr       = vm_state_base + OFFSET_CALL_ARGC
    def irep_table_addr_addr = vm_state_base + OFFSET_IREP_TABLE
    def array_sp_addr        = vm_state_base + OFFSET_ARRAY_SP
    def init_method_id_addr  = vm_state_base + OFFSET_INIT_METHOD_ID
    def str_encoding_addr    = vm_state_base + OFFSET_STR_ENCODING
    def str_fill_addr        = vm_state_base + OFFSET_STR_FILL
    def str_index_addr       = vm_state_base + OFFSET_STR_INDEX
    def str_flag_addr        = vm_state_base + OFFSET_STR_FLAG
    def str_temp_addr        = vm_state_base + OFFSET_STR_TEMP
    def str_limit_addr       = vm_state_base + OFFSET_STR_LIMIT
    def str_saved_z_addr     = vm_state_base + OFFSET_STR_SAVED_Z
    def str_count_addr       = vm_state_base + OFFSET_STR_COUNT
    def str_skip_addr        = vm_state_base + OFFSET_STR_SKIP
    def str_target_addr      = vm_state_base + OFFSET_STR_TARGET
    def str_found_addr       = vm_state_base + OFFSET_STR_FOUND
    def str_found_end_addr   = vm_state_base + OFFSET_STR_FOUND_END
    def reg_slot_base_addr   = vm_state_base + OFFSET_REG_SLOT

    # Z レジスタ n (1始まり) の退避先アドレス
    #
    # 全インスタンスで共有するため、インスタンス番号によらず同じ場所を返す。
    def z_save_addr(index) = base + OFFSET_Z_SAVE + (index - 1)

    # ラダーの FOR に渡す回数の置き場所
    #
    # Z の退避先と同じく全インスタンスで共有するため、絶対アドレスを返す。
    def ladder_instances_addr = base + OFFSET_LADDER_INSTANCES
    def ladder_steps_addr     = base + OFFSET_LADDER_STEPS

    # 経過時間とクロックパルスの前回の状態
    #
    # 時間はインスタンスごとに違うものではないので、Z の退避先と同じく
    # インスタンス 0 のブロックに置いて全インスタンスで共有する。
    def ticks_addr     = base + OFFSET_TICKS
    def tick_prev_addr = base + OFFSET_TICK_PREV

    # クロックパルスの値スロットの先頭 (周期はミリ秒)
    def clock_slot_addr(period_ms) = base + CLOCK_OFFSETS.fetch(period_ms)

    # そのスロットのタグと値
    def clock_tag_addr(period_ms)   = clock_slot_addr(period_ms)
    def clock_value_addr(period_ms) = clock_slot_addr(period_ms) + SLOT_VALUE_OFFSET

    # 振り分け用のオペコード番号 (インスタンスごと)
    def dispatch_addr = vm_state_base + OFFSET_DISPATCH
    def pred_stop_addr = vm_state_base + OFFSET_PRED_STOP
    def ext2_addr      = vm_state_base + OFFSET_EXT2

    # --- ブロック内オフセット ---

    # 絶対アドレスをブロック先頭からのオフセットに変換する
    #
    # 生成される KV スクリプトはブロック先頭を Z レジスタに載せ、
    # ここで得たオフセットをインデックス修飾で足します (EM7:Z9)。
    # インスタンスによらず同じコードが使えるのはこのためです。
    def offset_of(addr) = addr - origin

    # 最後のインスタンスのブロック先頭
    def last_origin = base + (instances - 1) * instance_size

    # --- 値スロットのアドレス ---

    def reg_slot_addr(index)  = reg_file_base + index * SLOT_WORDS
    def reg_addr(index)       = reg_slot_addr(index) + SLOT_VALUE_OFFSET
    def reg_type_addr(index)  = reg_slot_addr(index) + SLOT_TYPE_OFFSET

    def pool_slot_addr(index) = pool_base + index * SLOT_WORDS
    def pool_addr(index)      = pool_slot_addr(index) + SLOT_VALUE_OFFSET
    def pool_type_addr(index) = pool_slot_addr(index) + SLOT_TYPE_OFFSET

    def bytecode_addr(offset) = bytecode_base + offset

    def device_table_addr(index) = device_table_base + index * DEVICE_TABLE_STRIDE

    def irep_table_addr(index) = irep_table_base + index * IREP_TABLE_STRIDE
    def frame_addr(index)      = frame_stack_base + index * FRAME_WORDS

    # ユーザー定義メソッド ID => 本体の irep 番号 (0 = 未定義)
# メソッド表は **クラス × 名前**
    #
    # **呼ぶ側はレシーバのクラスを知りません。** `c.value` の `c` がどの
    # クラスかは実行時に決まるので、探索も実行時です。1 本の表 (名前 → irep)
    # では、2 つのクラスが同じ名前を定義した時点で衝突します。
    #
    # 0 行目はトップレベル (`main`) です。
    def method_table_words = max_classes * max_methods
    def method_table_addr(class_number, id) = method_table_base + class_number * max_methods + id

    # 汎用グローバル変数。デバイスマッピングテーブルには「値ワード」の
    # アドレスを格納するため、GETGV/SETGV の EM デバイス経路をそのまま流用できる
    def general_global_slot_addr(index) = general_global_base + index * SLOT_WORDS
    def general_global_addr(index)      = general_global_slot_addr(index) + SLOT_VALUE_OFFSET

    # 配列プール。スロット番号から見出しの先頭を求める
    def array_slot_addr(index) = array_pool_base + index * array_slot_words

    # スロット内の要素 (値スロット) の先頭
    def array_element_addr(index, element)
      array_slot_addr(index) + ARRAY_HEADER_WORDS + element * SLOT_WORDS
    end

    # --- デバイス文字列 ---

    def device(addr)      = "#{device_name}#{addr}"
    def device_long(addr) = "#{device_name}#{addr}.L"

    # 固定領域は**バンクの先頭を足した絶対アドレス**で指す
    def fixed_device(offset)      = "#{fixed_device_name}#{fixed_host_addr(offset)}"
    def fixed_device_long(offset) = "#{fixed_device_name}#{fixed_host_addr(offset)}.L"

    # --- 表示用 ---

    # 可変領域 (EM) の一覧を [名前, 開始, 終了, ワード数] の配列で返す
    def regions
      list = [
        ["VM状態",            vm_state_base,       reg_file_base - 1],
        ["レジスタスタック",  reg_file_base,       frame_stack_base - 1],
        ["呼び出しスタック",  frame_stack_base,    method_table_base - 1],
        ["メソッド表",        method_table_base,   general_global_base - 1],
        ["汎用グローバル変数", general_global_base, array_pool_base - 1],
        ["配列プール",        array_pool_base,     array_pool_base + array_pool_words - 1],
        ["GC作業領域",        gc_work_base,        gc_work_base + GC_WORK_WORDS - 1],
      ]
      list << ["予備 (端数調整)", origin + content_size, origin + instance_size - 1] if padding.positive?
      list.map { |name, from, to| [name, from, to, to - from + 1] }
    end

    # 固定領域 (FM) の一覧。アドレスは FM のもの
    def fixed_regions
      list = [
        ["IREPテーブル", irep_table_base,   bytecode_base - 1],
        ["バイトコード", bytecode_base,     pool_base - 1],
        ["定数プール",   pool_base,         device_table_base - 1],
        ["シンボル表",   device_table_base, string_pool_base - 1],
        ["文字列定数",   string_pool_base,  class_table_base - 1],
        ["クラス表",     class_table_base,  class_table_base + max_classes - 1],
      ]
      if fixed_padding.positive?
        list << ["予備 (端数調整)", fixed_origin + fixed_content_size,
                 fixed_origin + fixed_instance_size - 1]
      end
      list.map { |name, from, to| [name, from, to, to - from + 1] }
    end

    def to_s
      "#{device_name}#{base}-#{device_name}#{last_addr} / " \
        "#{fixed_device_name}#{fixed_base}-#{fixed_device_name}#{fixed_last_addr} " \
        "(#{instances}インスタンス × #{instance_size}+#{fixed_instance_size}ワード)"
    end

    private

    def round_up(size, unit)
      return size if unit <= 1

      ((size + unit - 1) / unit) * unit
    end

    def validate!
      raise LayoutError, "base は 0 以上にしてください (#{@base})" if @base.negative?
      raise LayoutError, "fixed_base は 0 以上にしてください (#{@fixed_base})" if @fixed_base.negative?
      raise LayoutError, "instances は 1 以上にしてください (#{@instances})" if @instances < 1

      { "max_regs" => @max_regs, "max_bytecode" => @max_bytecode, "max_pool" => @max_pool,
        "max_symbols" => @max_symbols, "max_globals" => @max_globals,
        "max_ireps" => @max_ireps, "max_frames" => @max_frames,
        "max_methods" => @max_methods, "max_classes" => @max_classes,
        "max_arrays" => @max_arrays,
        "max_array_len" => @max_array_len }.each do |name, value|
        raise LayoutError, "#{name} は 1 以上にしてください (#{value})" if value < 1
      end

      # **オフセットはインデックスレジスタに載せます。** 基点はリテラルなので
      # バンクをまたいでも構いませんが、ここは 16 ビットに収めます
      if fixed_last_addr > MAX_FIXED_OFFSET
        raise LayoutError, "固定領域が大きすぎます " \
                           "(先頭から #{fixed_last_addr} ワード目 > #{MAX_FIXED_OFFSET})。" \
                           "**インデックスレジスタが 16 ビットです**"
      end

      validate_fixed_device!
    end

    # 固定領域がデバイスの外に出ていないか
    #
    # **ZF は 4 バンク (131072 ワード) で終わりです。** 基点はリテラルなので
    # 16 ビットの検査では引っ掛からず、いままでは `ZF131072` 以降を黙って
    # 出していました (1 インスタンス 32768 ワードで 2 台にすると起きる)。
    #
    # ZR (三菱) の容量はファイルレジスタ設定で変わり、ホストからは分からない
    # ので見ません。**符号付き INT の上限は機種側で見ます**
    # (`tools/devices.rb` の MelsecDevices)。
    def validate_fixed_device!
      return unless fixed_device_name == FIXED_DEVICE_NAME

      last = fixed_host_addr(fixed_last_addr)
      limit = FIXED_BANK_SIZE * 4 - 1
      return if last <= limit

      raise LayoutError, "固定領域が #{fixed_device_name} の外に出ます " \
                         "(#{fixed_device_name}#{last} > #{fixed_device_name}#{limit})。" \
                         "**#{fixed_device_name} は #{FIXED_BANK_SIZE} ワード × 4 バンクです** " \
                         "(fixed_bank #{fixed_bank} / 1 インスタンス #{fixed_instance_size} ワード × " \
                         "#{instances})"
    end
  end
end
