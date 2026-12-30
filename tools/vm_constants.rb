# frozen_string_literal: true

# VM の定数
#
# メモリ配置に依存しない値だけをここに置きます。
# アドレスは設定によって変わるため MemoryLayout が扱います。

module FaRuby
  module VmConstants
    # --- 値スロット ---
    #
    # レジスタ・定数プール・汎用グローバル変数は共通の「値スロット」形式で
    # 格納します。1 スロット = 4 ワード。
    #
    #   +0 : 型タグ (TT_*)          .U でアクセス
    #   +1 : 値 下位ワード          ┐ .L でアクセス (+1 が起点)
    #   +2 : 値 上位ワード          ┘
    #   +3 : 予備 (将来の拡張用)
    #
    # 生成コードはスロット先頭を Z に載せ、タグを EM0:Z、値を EM1.L:Z で
    # 指します。1 本の Z で両方を扱えるようにするためです。
    SLOT_WORDS        = 4
    SLOT_TYPE_OFFSET  = 0
    SLOT_VALUE_OFFSET = 1

    # --- 値の型タグ ---
    #
    # .mrb バイナリには実行時の型情報が含まれないため、本プロジェクトで
    # 定義した番号です (mruby/c の mrbc_vtype に倣った命名)。
    # TT_EMPTY = 0 はレジスタクリア直後の状態と一致します。
    #
    # 【重要】この並び順には意味があります。Ruby で偽になるのは nil と false
    # だけなので、偽の 2 つを真より小さい番号に置いてあります。真偽判定が
    # 「タグ >= TT_TRUE」の1比較で済みます。並べ替えないでください。
    TT_EMPTY   = 0     # 未初期化 (nil と同じく偽として扱う)
    TT_NIL     = 1
    TT_FALSE   = 2
    TT_TRUE    = 3
    TT_INTEGER = 4
    TT_FLOAT   = 5
    TT_SYMBOL  = 6
    TT_STRING  = 7     # 以降は未実装 (領域予約のみ)
    TT_ARRAY   = 8
    TT_HASH    = 9
    TT_OBJECT  = 10
    TT_DEVICE  = 11    # デバイス族への参照 ($DM など)
    TT_PROC    = 12    # メソッドの本体への参照。値は irep 番号
    TT_CLASS   = 13    # クラス参照。値は class_number
    # 組み込みクラス (`Array` / `Hash`)。値は BUILTIN_CLASS_*
    #
    # **利用者のクラスとは別のタグです。** `new` の中で作るものが違い、
    # メソッド表の行も持ちません。TT_CLASS の隣に置いてあるので、
    # `new` の受け手の検査は 13-14 の 1 範囲で済みます。
    TT_BUILTIN_CLASS = 14

    # --- デバイス参照 (TT_DEVICE) の表現 ---
    #
    # `$DM[100 + i]` のように実行時に決まるアドレスへアクセスするための値です。
    # `$DM` を読むとこの型の値になり、添字を付けると実際の読み書きになります。
    #
    #   値 下位ワード : ベースアドレス (裸の $DM なら 0)
    #   値 上位ワード : デバイス種別 + アクセス幅 * DEVICE_REF_ACCESS_SCALE
    #
    # 種別と幅を1ワードに詰めるのは、スロットの予備ワードを使うと OP_MOVE が
    # 4 ワード目まで複製する必要が出て、複製のたびに費用がかかるためです。
    # 種別は 0-9、幅は 0-4 なので 16 倍で分離できます。
    DEVICE_REF_ACCESS_SCALE = 16

    # これ以下のタグが偽。Ruby で偽なのは nil と false だけ (0 も真)。
    TT_FALSY_MAX = TT_FALSE

    # --- 単精度実数 (IEEE754) の特殊値 ---
    #
    # Ruby の 1.0 / 0 は Infinity で例外にならないが、KV スクリプトで
    # 0 除算を実行すると軽度エラー CR2012 が出る。そのため除数が 0 のときは
    # 除算を実行せず、ビット列を直接書き込む。下位ワードはいずれも 0。
    FLOAT_POS_INF_HI = 0x7F80   # +Infinity (0x7F800000)
    FLOAT_NEG_INF_HI = 0xFF80   # -Infinity (0xFF800000)
    FLOAT_NAN_HI     = 0x7FC0   # NaN       (0x7FC00000)

    # 値を持たない型の値ワード
    #
    # true を 1、false と nil を 0 にしてあるのは、ビットデバイスへの書き込みを
    # 値だけで判定できるようにするためです ($MR10 = true も $MR10 = 1 も ON)。
    TT_CANONICAL_VALUE = {
      TT_EMPTY  => 0,
      TT_NIL    => 0,
      TT_FALSE  => 0,
      TT_TRUE   => 1,
      TT_OBJECT => 0,   # トップレベルの self (main)
    }.freeze

    # --- デバイスタイプ ---
    DEVICE_TYPE_EM = 0
    DEVICE_TYPE_DM = 1
    DEVICE_TYPE_ZF = 2
    DEVICE_TYPE_R  = 3
    DEVICE_TYPE_MR = 4
    DEVICE_TYPE_B  = 5
    DEVICE_TYPE_L  = 6
    DEVICE_TYPE_CR = 7   # インデックス修飾不可のため非対応
    DEVICE_TYPE_T  = 8
    DEVICE_TYPE_C  = 9

    # 文字列を書けるデバイス
    #
    # ビットデバイスに文字列を書く意味は無く、書けたとしてもビット単位の
    # 読み書きになって表示器から読めません。
    STRING_DEVICE_TYPES = [DEVICE_TYPE_EM, DEVICE_TYPE_DM, DEVICE_TYPE_ZF].freeze

    # --- ワードデバイスのアクセス幅 ---
    #
    #   $DM100   → ACCESS_S  (.S)  16ビット符号付き ※既定
    #   $DM100U  → ACCESS_U  (.U)  16ビット符号なし
    #   $DM100L  → ACCESS_L  (.L)  32ビット符号付き
    #   $DM100D  → ACCESS_D  (.D)  32ビット符号なし
    #   $DM100F  → ACCESS_F  (.F)  単精度実数 (未実装)
    ACCESS_S = 0
    ACCESS_U = 1
    ACCESS_L = 2
    ACCESS_D = 3
    ACCESS_F = 4

    # 文字列をデバイスへ書く
    #
    # 幅ではなく「文字列として書く」という指定です。長さ (ASCII での文字数) は
    # 同じワードに `ACCESS_STR + 長さ * ACCESS_STR_LENGTH_SCALE` で詰めます。
    # 長さ 0 は終端付き、1 以上は固定長です。
    #
    # 既存の幅は 0-5 なので、**6 以上なら文字列**と 1 比較で分かります。
    ACCESS_STR = 6
    ACCESS_STR_LENGTH_SCALE = 16

    # 個別ビット。ビットデバイスをサフィックス無しで書いたとき
    #
    # 0 (ACCESS_S) と区別する必要があります。ビットデバイスに幅を付けると
    # 整数として扱われるため、「幅の指定が無い」ことを表す値が要ります。
    ACCESS_BIT = 5

    # Ruby シンボルのサフィックス文字 → ACCESS_*
    ACCESS_SUFFIXES = {
      ""  => ACCESS_S,   # 既定は16ビット符号付き
      "S" => ACCESS_S,
      "U" => ACCESS_U,
      "L" => ACCESS_L,
      "D" => ACCESS_D,
      "F" => ACCESS_F,
    }.freeze

    # ACCESS_* が占有するワード数
    ACCESS_WORDS = {
      ACCESS_S => 1, ACCESS_U => 1,
      ACCESS_L => 2, ACCESS_D => 2, ACCESS_F => 2,
    }.freeze

    ACCESS_NAMES = {
      ACCESS_S => "16bit符号付き", ACCESS_U => "16bit符号なし",
      ACCESS_L => "32bit符号付き", ACCESS_D => "32bit符号なし",
      ACCESS_F => "実数", ACCESS_BIT => "ビット",
    }.freeze

    # --- VM 状態 ---
    VM_STOPPED  = 0
    VM_RUNNING  = 1
    VM_FINISHED = 2
    VM_ERROR    = 3

    # デバイスマッピングテーブル 1 エントリのワード数
    #
    # シンボル 1 つにつき 1 エントリで、+3 の種別によって意味が変わります。
    #
    #   種別 0 (値)         +0 device_type / +1 device_address / +2 access_type
    #   種別 1 (デバイス族) 同上。アドレスを持たず、添字で決める
    #   種別 2 (メソッド)   +0 METHOD_* / +1 ユーザー定義メソッドID / +2 引数の数
    DEVICE_TABLE_STRIDE = 4
    DEVICE_TABLE_KIND_OFFSET = 3

    # シンボルの種別
    #
    # `$` で始まるシンボルはグローバル変数 (デバイスか汎用グローバル)、
    # それ以外はメソッド名です。同じシンボル表を OP_GETGV / OP_SETGV と
    # OP_SEND が共有するため、種別で振り分けます。
    SYMBOL_KIND_VALUE   = 0
    SYMBOL_KIND_FAMILY  = 1
    SYMBOL_KIND_METHOD  = 2
    SYMBOL_KIND_SETTING = 3   # FARUBY_ で始まる定数 (OP_SETCONST が使う)
    # 桁付きのデバイス ($DM100T6)。**読むときに文字列になる**
    #
    # 幅ワードを見れば分かりますが、種別に持たせると `OP_GETGV` が種別を
    # 1 回見るだけで 3 つに分けられます。普通の読み取りが 1 比較で済むように
    # するための区別で、**命令の本体に置いた比較はその命令が走るたびに効く**
    # ためです。詳細は [文字列の計画](../doc/string.md)。
    SYMBOL_KIND_STR_DEVICE = 4
    # 汎用グローバル変数 ($foo)。**値スロットをそのまま持ちます**
    #
    # デバイスと違って幅がありません。Ruby の値をそのまま置く場所なので、
    # 型タグごと写せば実数も配列もハッシュも文字列も持てます。
    SYMBOL_KIND_GLOBAL = 5
    # クラス名 (`Counter`)。1 ワード目にホストが振ったクラス番号
    #
    # **クラスはコンパイル時に分かります。** `OP_CLASS` も `OP_GETCONST` も
    # 実行時に作るのではなく、ここから番号を読んで `TT_CLASS` を置くだけです。
    SYMBOL_KIND_CLASS = 6
    # クラスのインスタンス変数 (`@n`)。1 ワード目が「何番目か」
    #
    # **オブジェクトごとに別の場所です。** 置き場所はレシーバ (self) の
    # プールスロットの n 番目の値スロットで、`@foo` と `$foo` が枠を
    # 分け合う汎用グローバルとは別です。
    #
    # **番号はコンパイル時に決まります。** ホストは「どの irep がどの
    # クラスのメソッドか」を知っているので、実行時に名前を探しません。
    # トップレベルの `@foo` は self が `main` 1 つなので、今までどおり
    # 汎用グローバル (`SYMBOL_KIND_GLOBAL`) のままです。
    SYMBOL_KIND_IVAR = 7
    # 組み込みクラスの名前 (`Array` / `Hash`)。1 ワード目が BUILTIN_CLASS_*
    #
    # **利用者の定数と区別するために要ります。** 大文字の名前は `OP_CLASS` に
    # 出てこなければ定数として登録されるので、これが無いと `Array` が
    # 未代入の値スロットになり、`.new` が型違いで止まります。
    SYMBOL_KIND_BUILTIN_CLASS = 8

    # --- 組み込みクラス ---

    # `Array.new` / `Hash.new` のレシーバ
    #
    # **クラス番号とは別の空間です。** 利用者のクラスはメソッド表の行を
    # 持ちますが、組み込みクラスは `new` だけで、表を引きません。
    BUILTIN_CLASS_ARRAY = 1
    BUILTIN_CLASS_HASH  = 2

    # 名前 => 番号。ホストがシンボル表に載せるときに引く
    BUILTIN_CLASSES = {
      "Array" => BUILTIN_CLASS_ARRAY,
      "Hash"  => BUILTIN_CLASS_HASH,
    }.freeze

    # --- クラス ---

    # トップレベル (`main`) のクラス番号
    #
    # **トップレベルの `def` もメソッド表に入ります。** 0 行目が `main` で、
    # `class Foo` が 1 から順に付きます。
    CLASS_MAIN = 0

    # クラス表の「特異クラスが無い」印
    #
    # **クラス番号は 1 から振ります** (0 行目は main) ので、0 を印に使えます。
    # `Counter.limit` のレシーバはクラスなので、呼ぶ側は表を 1 回引いて
    # クラスメソッドの行を得ます。0 ならそのクラスに `def self.` が無い、
    # つまり「そんなメソッドは無い」です。
    CLASS_SINGLETON_NONE = 0

    # --- faRuby の設定定数 ---
    #
    # `FARUBY_STR_FILL = 0x20` のように書くと OP_SETCONST になります。
    # ホストが名前に番号を振り、VM は起動時に 1 回 VM 状態へ書くだけです。
    # 走るのは起動時だけなので、使う側の経路には何も足しません。
    #
    # `FARUBY_` で始まって表に無い名前は転送前に止めます。実行時に気づくより
    # 早く、書き間違いがそのまま動いてしまうこともありません。
    SETTING_NONE     = 0
    SETTING_STR_FILL = 1

    SETTING_NAMES = {
      "FARUBY_STR_FILL" => SETTING_STR_FILL,
    }.freeze

    # 設定定数の接頭辞。これで始まる定数だけを faRuby のものとして扱います
    SETTING_PREFIX = "FARUBY_"

    # --- 経過時間 ---
    #
    # faRuby が用意するグローバル変数で、数え始めてからのミリ秒を返します。
    # 生成スクリプトがクロックパルスの立ち上がりを数えて進めます。
    #
    # **電源を入れ直しても 0 に戻りません。** 値は EM / D に残るので、
    # 切っていた間を飛ばして続きから数えます (実機で確認)。差で時間を見る
    # 使い方なので、起点を取り直せば困りません。
    #
    # **設定定数と接頭辞が同じですが別物です。** 設定定数は `$` を付けない
    # 定数 (`FARUBY_STR_FILL = 0x20`) で、こちらは `$` の付くグローバル変数
    # です。見た目で分かれるので混ざりません。
    #
    # **利用者が書いても意味がありません。** 次のスキャンで生成スクリプトが
    # 足し込むので、書いた値はそのまま数え続ける起点になるだけです。
    TICKS_SYMBOL = "$FARUBY_TICKS"

    # クロックパルスそのもの。周期 (ミリ秒) => 名前
    #
    # **真偽値を返します。** 生成スクリプトが値スロットへタグごと書くので、
    # `if $FARUBY_CLOCK_1S` がそのまま使えます。1 / 0 の整数だと Ruby では
    # 0 も真になり、条件として書けません。
    #
    # 点滅のような用途はデバイスへ写すだけで足ります ($MR100 = $FARUBY_CLOCK_1S)。
    CLOCK_SYMBOLS = {
      10   => "$FARUBY_CLOCK_10MS",
      100  => "$FARUBY_CLOCK_100MS",
      1000 => "$FARUBY_CLOCK_1S",
    }.freeze

    # faRuby が用意するグローバル変数の全部
    #
    # **`$FARUBY_` で始まってここに無い名前は転送前に止めます。** 通すと
    # 普通のグローバル変数になり、いつまでも 0 を返す変数ができるだけで
    # 書き間違いに気づけません。設定定数 (SETTING_NAMES) と同じ扱いです。
    RESERVED_GLOBALS = [TICKS_SYMBOL, *CLOCK_SYMBOLS.values].freeze

    # --- ソースの文字コード ---
    #
    # バイト列は変換しません。覚えておくのは種別だけで、`length` と `[]` が
    # 文字の切れ目を見つけるのに使います。
    ENCODING_UTF8  = 0   # 既定
    ENCODING_SJIS  = 1
    ENCODING_ASCII = 2

    # マジックコメントの表記 => ENCODING_*
    #
    # mrbc はマジックコメントを見ていないため、読むのは faRuby の仕事です。
    ENCODING_NAMES = {
      "utf-8" => ENCODING_UTF8, "utf8" => ENCODING_UTF8,
      "shift_jis" => ENCODING_SJIS, "sjis" => ENCODING_SJIS,
      "windows-31j" => ENCODING_SJIS, "cp932" => ENCODING_SJIS,
      "ascii" => ENCODING_ASCII, "us-ascii" => ENCODING_ASCII,
      "binary" => ENCODING_ASCII, "ascii-8bit" => ENCODING_ASCII,
    }.freeze

    # --- 組み込みメソッド ---
    #
    # メソッド名はホスト側で番号に解決してテーブルに載せます。VM は文字列を
    # 持たず、整数の分岐だけで振り分けます。
    #
    # 【重要】並び順に意味があります。**レシーバの型ごとに連続した番号**に
    # 並べ、型検査を範囲比較で済ませています。並べ替えないでください。
    #
    # 受け付ける型もタグの範囲で表せます。TT_STRING (7)・TT_ARRAY (8)・
    # TT_HASH (9) が隣り合っているため、「文字列と配列」「配列とハッシュ」の
    # ような組も 1 つの範囲になります。並びは METHOD_RECEIVER_GROUPS を参照。
    METHOD_NONE    = 0   # 未対応 (実行時エラー)
    METHOD_NE      = 1   # !=
    METHOD_NOT     = 2   # !
    METHOD_MOD     = 3   # %
    METHOD_ABS     = 4
    METHOD_TO_I    = 5
    METHOD_TO_F    = 6
    METHOD_FLOOR   = 7
    METHOD_ROUND   = 8
    # 単項の符号。**mruby は -x を x.-@() にします** (リテラルは畳み込むので
    # `-1` は届きません)。整数と実数の両方を受けます
    METHOD_NEG     = 9    # -@
    METHOD_UPLUS   = 10   # +@。何もしない
    METHOD_TIMES   = 11   # ブロックを取る
    METHOD_UPTO    = 12   # ブロックを取る
    # ビット演算。整数だけ。実数を渡すと止まる
    METHOD_BIT_AND = 13   # &
    METHOD_BIT_OR  = 14   # |
    METHOD_BIT_XOR = 15   # ^
    METHOD_BIT_NOT = 16   # ~
    METHOD_SHIFT_R = 17   # >>
    METHOD_LENGTH  = 18   # length / size。文字列・配列・ハッシュ
    METHOD_EMPTY_P = 19   # empty?。文字列・配列・ハッシュ
    # << は整数なら左シフト、文字列と配列なら継ぎ足し。Ruby と同じ
    METHOD_CONCAT  = 20
    METHOD_EACH    = 21   # 配列とハッシュ。ブロックを取る
    METHOD_PUSH    = 22   # push。配列だけ (Ruby の String に push は無い)
    METHOD_KEY_P   = 23   # key?
    METHOD_KEYS    = 24
    METHOD_VALUES  = 25
    # $DML[100, 3]。デバイス参照から連続した値を配列にする
    METHOD_SLICE   = 26
    # レシーバが self (トップレベルの main)。ブロックを取る
    #
    # **末尾に置くのは番号を振り直さずに済ませるため**です。番号はレシーバの
    # 型ごとに連続していればよく、タグの大小とは関係しません。
    METHOD_LOOP    = 27
    # Class#new。**レシーバはクラスで、引数の数は initialize が決めます**
    #
    # 組み込みは引数の数を表と突き合わせますが、`new` はクラスごとに違う
    # ので、その検査だけ飛ばして `OP_ENTER` に任せます。
    METHOD_NEW     = 28
    # 配列とハッシュの述語。ブロックを取る
    #
    # **末尾に置くのは番号を振り直さずに済ませるため**です (METHOD_LOOP と
    # 同じ理由)。レシーバの区分は METHOD_RECEIVER_GROUPS の末尾を
    # 「配列・ハッシュ」にして受けます。
    #
    # 止める条件と、止まったときの値だけが違います。
    #   any?  真で止まって true、尽きたら false
    #   all?  偽で止まって false、尽きたら true
    #   none? 真で止まって false、尽きたら true
    METHOD_ANY_P   = 29   # any?
    METHOD_ALL_P   = 30   # all?
    METHOD_NONE_P  = 31   # none?
    # 文字列の置換。**レシーバも引数 2 つも文字列**で、正規表現は扱いません
    #
    # **末尾に置くのは番号を振り直さずに済ませるため**です (METHOD_LOOP と
    # 同じ理由)。これで「それ以上すべて」の区分が「文字列」になるので、述語は
    # METHOD_NONE_P で区切ります。
    # **`gsub` は入っていません。** 置き換えが何か所にもなると結果の長さを
    # 走査の前に決められず、`vm_error` を FOR の中に置けません (BREAK は
    # 内側のループを抜けるだけです)。別の段階にします。
    METHOD_SUB     = 32   # sub。最初の 1 つだけ

    # レシーバが数値でなければならない範囲 (区分の先頭)
    METHOD_NUMERIC_MIN = METHOD_MOD
    METHOD_NUMERIC_MAX = METHOD_SHIFT_R

    # メソッド番号の区分 => 受け付けるレシーバのタグ
    #
    # [番号の上限, タグの下限, タグの上限, 名前] を上から順に見ます。**上限 nil
    # は末尾の区分**で、それ以上の番号がすべて入ります。生成コードもシミュレータも
    # この表から作るので、メソッドを足すときはここだけを直します。
    #
    # METHOD_NUMERIC_MIN 未満 (!= と !) はどの型でも呼べるため区分がありません。
    METHOD_RECEIVER_GROUPS = [
      [METHOD_SHIFT_R, TT_INTEGER, TT_FLOAT, "数値"],
      [METHOD_EMPTY_P, TT_STRING,  TT_HASH,  "文字列・配列・ハッシュ"],
      # << だけはタグが飛ぶ (整数 4、文字列 7、配列 8)。範囲では実数と
      # シンボルも通ってしまうため、**本体で型ごとに分けて弾きます**
      [METHOD_CONCAT,  TT_INTEGER, TT_ARRAY, "整数・文字列・配列"],
      [METHOD_EACH,    TT_ARRAY,   TT_HASH,  "配列・ハッシュ"],
      [METHOD_PUSH,    TT_ARRAY,   TT_ARRAY, "配列"],
      [METHOD_VALUES,  TT_HASH,    TT_HASH,  "ハッシュ"],
      [METHOD_SLICE,   TT_DEVICE,  TT_DEVICE, "デバイス参照"],
      [METHOD_LOOP,    TT_OBJECT,  TT_OBJECT, "self"],
      [METHOD_NEW,     TT_CLASS,   TT_BUILTIN_CLASS, "クラス"],
      # any? / all? / none?。番号を振り直さずに足すため末尾に置いたものです
      [METHOD_NONE_P,  TT_ARRAY,   TT_HASH,   "配列・ハッシュ"],
      # **末尾は sub** です。同じく末尾に足したので、「それ以上すべて」の
      # 区分もここになります
      [nil,            TT_STRING,  TT_STRING, "文字列"],
    ].freeze

    # メソッド番号 => 受け付けるレシーバのタグの範囲 ([下限, 上限])
    #
    # 型を問わないメソッド (!= と !) は nil。生成コード・シミュレータ・
    # テストがこの 1 か所を見るので、区分を足しても答えがずれません。
    def method_receiver_tags(code)
      return nil if code < METHOD_NUMERIC_MIN

      METHOD_RECEIVER_GROUPS.each do |max_code, tag_min, tag_max, _label|
        return [tag_min, tag_max] if max_code.nil? || code <= max_code
      end
      nil
    end
    module_function :method_receiver_tags

    # メソッド名 => [番号, 引数の数]
    BUILTIN_METHODS = {
      "!="     => [METHOD_NE,     1],
      "!"      => [METHOD_NOT,    0],
      "%"      => [METHOD_MOD,    1],
      "abs"    => [METHOD_ABS,    0],
      "to_i"   => [METHOD_TO_I,   0],
      "to_f"   => [METHOD_TO_F,   0],
      "floor"  => [METHOD_FLOOR,  0],
      "round"  => [METHOD_ROUND,  0],
      "-@"     => [METHOD_NEG,    0],
      "+@"     => [METHOD_UPLUS,  0],
      "&"      => [METHOD_BIT_AND, 1],
      "|"      => [METHOD_BIT_OR,  1],
      "^"      => [METHOD_BIT_XOR, 1],
      "~"      => [METHOD_BIT_NOT, 0],
      ">>"     => [METHOD_SHIFT_R, 1],
      "times"  => [METHOD_TIMES,  0],
      "upto"   => [METHOD_UPTO,   1],
      "length" => [METHOD_LENGTH, 0],
      "size"   => [METHOD_LENGTH, 0],
      "empty?" => [METHOD_EMPTY_P, 0],
      "each"   => [METHOD_EACH,   0],
      "<<"     => [METHOD_CONCAT, 1],
      "push"   => [METHOD_PUSH,   1],
      "key?"   => [METHOD_KEY_P,  1],
      "keys"   => [METHOD_KEYS,   0],
      "values" => [METHOD_VALUES, 0],
      "[]"     => [METHOD_SLICE,  2],
      "loop"   => [METHOD_LOOP,   0],
      "any?"   => [METHOD_ANY_P,  0],
      "all?"   => [METHOD_ALL_P,  0],
      "none?"  => [METHOD_NONE_P, 0],
      "sub"    => [METHOD_SUB,    2],
      # 引数の数は initialize が決めるので、ここの 0 は使いません
      "new"    => [METHOD_NEW,    0],
    }.freeze

    # ブロックを取るメソッド。OP_SENDB でしか呼べない
    #
    # レシーバの型で並べたため連続していません。判定は 1 比較では済まず、
    # OP_SENDB / OP_SEND のどちらもこの集合を並べて振り分けます。
    # **`new` も入っています。** `Array.new(8) { |i| }` のためで、
    # 利用者のクラスにブロックを渡すのは OP_SENDB の中で弾きます
    BLOCK_METHODS = [METHOD_TIMES, METHOD_UPTO, METHOD_EACH, METHOD_LOOP,
                     METHOD_ANY_P, METHOD_ALL_P, METHOD_NONE_P,
                     METHOD_NEW].freeze

    # 番号 => 生成コードのコメントに使う名前
    #
    # size は length と同じ番号なので、先に現れた方が残ります。
    METHOD_NAMES = BUILTIN_METHODS.each_with_object({}) do |(name, (code, _argc)), names|
      names[code] ||= name
    end.freeze

    # 述語。ブロック付きでもブロック無しでも呼べる
    PREDICATE_METHODS = [METHOD_ANY_P, METHOD_ALL_P, METHOD_NONE_P].freeze

    # ブロック付きとブロック無しの両方で呼べるもの
    #
    # **`new` は引数の数が違います。** `Array.new(8)` と `Array.new(8) { }`
    # で表の数と合わないため、突き合わせを飛ばす枝が要ります。
    #
    # **述語は引数を取りません。** 表も 0 なので、ブロック無しの呼び出しは
    # そのまま数が合います。`a.all?` は `a.all? { |x| x }` と同じ意味で、
    # **中身をそのまま返すブロック**を渡したものとして回します
    # (doc/roadmap.md「ブロック無しの述語」)。
    BLOCK_AND_PLAIN_METHODS = [METHOD_NEW, *PREDICATE_METHODS].freeze

    # ブロックを取らないメソッド。OP_SEND / OP_SSEND の振り分けはこれだけを並べる
    BUILTIN_PLAIN_METHODS =
      METHOD_NAMES.reject { |code, _|
        BLOCK_METHODS.include?(code) && !BLOCK_AND_PLAIN_METHODS.include?(code)
      }.freeze

    # --- ユーザー定義メソッド ---
    #
    # 組み込みに無い名前にはホスト側で 1 から通し番号を振ります。シンボル表は
    # irep ごとに別なので、同じ名前が複数のエントリに現れます。番号を挟むことで
    # どのエントリから呼んでも同じメソッドに行き着きます。
    #
    # `OP_DEF` が「メソッド表[番号] = irep 番号」を書き、`OP_SSEND` が引きます。
    # 0 は「ユーザー定義メソッドではない」印なので、番号は 1 から始めます。
    METHOD_ID_NONE = 0

    # メソッド表に入っている irep 番号 0 は「まだ定義されていない」を表します。
    # irep 0 はトップレベルでメソッドの本体にはならないため、印として使えます。
    METHOD_UNDEFINED = 0

    # OP_ENTER のオペランド (aspec) から必須引数の数を取り出すシフト量
    #
    #   引数 1 個 → 0x040000 (262144)
    #   引数 2 個 → 0x080000 (524288)
    #
    # 残りのビットが立っていれば省略可能引数・可変長・キーワードのいずれかで、
    # faRuby はいずれも未対応です。
    ASPEC_REQ_SHIFT = 18
  end
end
