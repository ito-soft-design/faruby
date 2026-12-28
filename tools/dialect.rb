# frozen_string_literal: true

require_relative "vm_constants"
require_relative "devices"
require_relative "device_set"
require_relative "melsec_types"
require_relative "opcode_table"

module FaRuby
  # 生成コードの方言
  #
  # **命令の意味は機種によらず同じで、違うのは文の書き方だけです。**
  # デバイスの指し方 (`EM0:Z9`、`.L`、`.F`) は KV-5000 の KV スクリプトでも
  # KV-X500 の ST でも同じなので、差し替えるのは代入・条件・ループ・
  # いくつかの関数名に限られます。
  #
  # 生成器は KV スクリプトの形で文を組み立て、ここで書き直します。
  # KV 向けは何も変えないので、この層を挟んでも出力は 1 バイトも変わりません。
  class Dialect
    include VmConstants

    # 機種の一覧。**設定の `models:` の見出しはこの名前です**
    def self.models = all.map(&:model)

    def self.all = CLASSES.map(&:new)

    # 機種名から方言を引く
    def self.for(model)
      all.find { |dialect| dialect.model == model } ||
        raise(ArgumentError, "知らない機種です: #{model.inspect} (#{models.join(', ')})")
    end

    # 書き出し先 (plc の下)。**エンジニアリングツールのプロジェクトと同じ場所**で、
    # 末尾のフォルダ名が機種名そのものです
    #
    #   keyence/KV-5000    KV Studio のプロジェクト
    #   mitsubishi/Q       GX Works2 のプロジェクト
    def directory = "#{vendor}/#{model}"

    # デバイスの指し方。**方言と対で決まります**
    def devices_for(layout, emitter) = KvDevices.new(layout, emitter)

    # 1 文を書き直す
    def statement(text) = text

    # コメント 1 行
    def comment(text) = text.empty? ? "'" : "' #{text}"

    # 実数を整数へ代入したときに四捨五入されるか
    #
    # **KV スクリプトは 0 方向へ切り捨てます** (実機で確認済み)。生成コードは
    # `to_i` / `floor` / `round` とデバイスへの書き込みでそれを当てにしています。
    def rounds_float_to_int? = false

    # この機種で出す命令を選ぶ
    #
    # **新しい機種は段階を追って育てます。** KV 版も整数から始めて、メソッド・
    # ブロック・配列・文字列と足しながら、都度実機で確かめてきました
    # ([ロードマップ](../doc/roadmap.md))。一度に全部書き上げてから初めて
    # 動かすと、機種差がまとめて降ってきます。
    #
    # **外した命令は「未知のオペコード」で止まります。** 使ったプログラムが
    # 静かに壊れることはありません。
    def select_opcodes(opcodes) = opcodes

    # 指せないデバイス種別。**分岐ごと生成コードから外します**
    #
    # 言語の違いではなく、その機種で書けない文です。外した種別は VM が
    # 知らない種別として扱い、使おうとしたプログラムは実行時に止まります。
    def unsupported_devices = []

    # Ruby プログラムから触れるラダーのデバイス
    #
    # **メーカーごとの表から、この機種が指せないものを外したもの**です。
    # 外した番号は空けたまま残します (tools/device_set.rb)。
    def device_set = @device_set ||= base_device_set.without(*unsupported_devices)

    def base_device_set = DeviceSet.keyence

    # 1 ワードに置ける、本物の値とぶつからない番号
    #
    # 「どの群でもない」「探している文字が無い」を表すのに使います。
    # **三菱の INT は符号付きなので 65535 が入りません。** 上限が違うだけで
    # 意味は同じです。
    def word_sentinel = 65_535

    # スクリプトと一緒に出す付き物。名前 => 中身
    #
    # **KV は変数を宣言しません。** デバイスを直に指すので、生成物は
    # スクリプトだけです。三菱はラベルを先に登録する必要があるため、
    # ここでその一覧を出します。
    def companion_files(_devices) = {}

    # 出来上がったスクリプトに最後に手を入れる
    #
    # **1 文ずつでは直せないものだけです。** 前後の行を見ないと分からない
    # ものがここに来ます。
    def finish(source, _devices) = source

    # スクリプトを分けるか
    #
    # **KV Studio には 1 スクリプトの上限があります** (文字数と、対のない
    # LABEL / CJ / GOTO の数)。ステップのループもラダーに置くしかないので、
    # 命令の振り分けを組ごとの別スクリプトに分け、ラダーが順に呼びます。
    #
    # **三菱にはその上限がありません。** 1 本にまとめると、組ごとの関門
    # (「自分の担当か」の判定と、実行済みの目印) がまるごと要らなくなり、
    # ステップのループも ST の中に置けます。
    def splits_scripts? = true

    # ビットデバイスに真偽を書く
    #
    # **KV スクリプトでも ST でも `TRUE` / `FALSE` の代入で書けます。**
    # 以前はタイマ・カウンタの接点だけ `SET` / `RES` を使い、他は 1 / 0 を
    # 代入していましたが、種類による違いは要りませんでした。
    def write_bit(device, on) = "#{device} = #{on ? 'TRUE' : 'FALSE'}"

    # クロックパルス。周期 (ミリ秒) => デバイス
    #
    # **設定ではなく機種に付いて回るものです。** どの番号が何秒かは PLC が
    # 決めており、利用者に選ぶ余地がありません。番号は生成スクリプトに
    # 焼き込まれるため、変えたら `rake vm_core` で出し直す必要もあります。
    #
    # **利用者はこのデバイスを直に読めません。** KV の CR はインデックス修飾が
    # できず faRuby のデバイスアクセスに載らないためですが (doc/plc_devices.md)、
    # 生成スクリプトは固定アドレスで書くので当てはまりません。スキャンごとに
    # 値スロットへ写すことで、利用者はラダーを書かずに `$FARUBY_CLOCK_1S` と
    # して読めます。
    #
    # 鍵はどの機種でも 10 / 100 / 1000 です。番号だけが変わります。
    # 空を返す機種では時間を測れません (`$FARUBY_TICKS` は 0 のまま)。
    def clock_pulses = {}

    # 経過時間を数えるパルス。**いちばん細かいものを使います**
    #
    # **周期の半分よりスキャンタイムが長いと取りこぼします。** 立ち上がりを
    # 見るには、上がっている間に少なくとも 1 回スキャンが入る必要があります。
    # 10ms クロックなら 5ms より短いスキャンタイムが要ります。
    def tick_ms = clock_pulses.keys.min || 10
    def tick_pulse = clock_pulses[tick_ms]

    # 電源投入後の最初のスキャンだけ ON になる接点
    #
    # **これが起動の合図です。** 電源を切った時の状態は EM / D に残るので、
    # 実行中のまま切れたプログラムを先頭から走らせ直すのに使います。
    #
    # 空を返す機種では起動を見つけられません。中断地点から続きが走ります。
    def first_scan_pulse = nil
  end

  # KV-5000 の KV スクリプト。生成器が組み立てる形そのもの
  class KvsDialect < Dialect
    def vendor = "keyence"
    def model = "KV-5000"
    def name = "KV スクリプト"
    def extension = "kvs"

    # KV のクロックパルス (10ms / 100ms / 1s)。**実機で確認済み**
    #
    # `test_37_ticks` が KV-5000 と KV-X500 で 5 値一致。CR2004 の立ち上がりを
    # 数えた経過時間が実時間で進み、10 の倍数になり、その間に CR2005 が真と偽の
    # 両方を取りました。
    def clock_pulses = { 10 => "CR2004", 100 => "CR2005", 1000 => "CR2006" }

    # 電源投入後の最初のスキャンだけ ON
    def first_scan_pulse = "CR2008"
  end

  # KV-X500 の ST (IEC 61131-3 準拠の構造化テキスト)
  #
  # 違うのは次の点だけです。
  #
  #   代入      a = b            → a := b;
  #   コメント   ' text           → // text
  #   条件      ELSE IF / END IF → ELSIF / END_IF;
  #   ループ     FOR a = b TO c   → FOR a := b TO c DO
  #             NEXT             → END_FOR;
  #   打ち切り   BREAK            → EXIT;
  #   シフト     SLA / SRA        → SHL / SHR
  #   符号反転   NEG(x)           → -(x)
  #
  # **`INC(x)` は使わず `x := x + 1;` に開きます。** ST にあるか分からない
  # ためで、開いても意味は同じです。
  #
  # 方言以外の違いが 1 つあります。**タイマ・カウンタ (T / C) は使えません。**
  class StDialect < Dialect
    def vendor = "keyence"
    def model = "KV-X500"
    def name = "ST"
    def extension = "st"

    # KV-5000 と同じ。**タイマ・カウンタは使えないが CR は読める**
    # (実機で確認済み。ST でも `IF CR2004 THEN` がそのまま通ります)
    def clock_pulses = { 10 => "CR2004", 100 => "CR2005", 1000 => "CR2006" }

    # KV-5000 と同じ
    def first_scan_pulse = "CR2008"

    # **ST の実数→整数は四捨五入です** (実機で確認済み)。
    #
    # KV-5000 では `3.7` が 3、`-2.7` が -2 でしたが、KV-X500 では 4 と -3 に
    # なりました。`to_i` が -3、その上に建つ `floor` が -4 とずれます。
    # 生成側で丸めた向きを見て 1 だけ戻します。
    def rounds_float_to_int? = true

    # **タイマ・カウンタは ST では読み取りもできません。**
    #
    # KV-5000 の KV スクリプトでは接点 (`T0:Z6`) と現在値 (`T0.D:Z6`) を
    # 読めましたが、KV-X500 で変換を通すとどちらも通りませんでした
    # (KV Studio が読み出しもできないと出します)。文の書き替えでは直らないので、
    # 分岐ごと外します。
    def unsupported_devices = [DEVICE_TYPE_T, DEVICE_TYPE_C]

    # コメントの書き方。**GX Works2 は (* *) なので機種で差し替えます**
    def comment(text) = wrap_comment(text)

    def statement(text)
      code, note = split_comment(text)
      "#{render(code)}#{note ? "   #{wrap_comment(note)}" : ""}"
    end

    # 行コメント 1 つ分。IEC の // が使えるならそちら
    def wrap_comment(text) = text.empty? ? "//" : "// #{text}"

    private

    # 行末の KV コメント (' より後ろ) を切り離す
    #
    # 文字列リテラルは生成コードに出てこないため、最初の ' で切って構いません。
    def split_comment(text)
      index = text.index("'")
      return [text.rstrip, nil] unless index

      [text[0...index].rstrip, text[(index + 1)..].strip]
    end

    def render(code)
      case code
      when "" then ""
      when "NEXT" then "END_FOR;"
      when "BREAK" then "EXIT;"
      when "ELSE" then "ELSE"
      when "END IF" then "END_IF;"
      when /\AELSE IF (.+) THEN\z/ then "ELSIF #{functions(Regexp.last_match(1))} THEN"
      when /\AIF (.+) THEN\z/ then "IF #{functions(Regexp.last_match(1))} THEN"
      when /\AFOR (.+?) = (.+?) TO (.+?)( STEP (.+))?\z/ then for_open(Regexp.last_match)
      when /\AINC\((.+)\)\z/ then increment(Regexp.last_match(1))
      when /\A[A-Z]+\([^=]*\)\z/ then "#{code};"   # SET / RES などの呼び出し
      else assignment(code)
      end
    end

    def for_open(match)
      step = match[5] ? " BY #{functions(match[5])}" : ""
      "FOR #{match[1]} := #{functions(match[2])} TO #{functions(match[3])}#{step} DO"
    end

    def increment(target) = "#{target} := #{target} + 1;"

    # 残りはすべて代入。**最初の = だけを置き換えます。**
    # 右辺に = は現れません (比較は条件の中だけ)
    def assignment(code)
      target, expr = code.split(" = ", 2)
      raise ArgumentError, "代入に見えません: #{code.inspect}" unless expr

      "#{target} := #{functions(expr)};"
    end

    # 関数名だけを差し替える。引数の中身はそのまま
    def functions(expr)
      expr.gsub(/\bSLA\(/) { "SHL(" }
          .gsub(/\bSRA\(/) { "SHR(" }
          .gsub(/\bNEG\(/) { "-(" }
    end
  end

  # MELSEC Q の ST (GX Works2)
  #
  # **書き方は KV-X500 の ST とほぼ同じで、違うのはコメントとデバイスの指し方**
  # です。指し方は tools/devices.rb の MelsecDevices が持ちます。
  #
  # 実機で確かめた性質は doc/melsec.md にあります。KV と同じだったもの
  # (整数除算の丸め・入れ子 EXIT・実数の丸め・ビット指定の制約) が多く、
  # 判断をやり直さずに済みました。
  class MelsecDialect < StDialect
    def vendor = "mitsubishi"
    def model = "Q"
    def name = "ST (GX Works2)"

    # 三菱の特殊リレー (10ms / 100ms / 1s)。**1s だけ番号が飛びます**
    #
    # **Q と iQ-R で確認済み** (`test_37_ticks_melsec` が 5 値一致)。
    #
    # **ラベルの型は `BIT` です。** IEC の表記の `BOOL` は GX Works2 が
    # 「データ型が不正」で弾きました。ワードの側が `INT` / `DINT` / `REAL` と
    # IEC の表記で通るので揃えていましたが、ビットだけ違いました。
    def clock_pulses = { 10 => "SM409", 100 => "SM410", 1000 => "SM412" }

    # 電源投入後の最初のスキャンだけ ON (初期処理完了後の 1 スキャン)
    def first_scan_pulse = "SM402"

    # GX Works2 のコメントは (* *)。// は使いません
    def wrap_comment(text) = text.empty? ? "(* *)" : "(* #{text} *)"

    # **ラベルの一覧は方言が持ちます。** 生成はファイルごとに別の emitter で
    # 行うので、デバイス層に持たせると 1 ファイルぶんしか集まりません。
    # 方言は 1 回の生成で 1 つなので、ここが全体の受け皿になります。
    def devices_for(layout, emitter)
      MelsecDevices.new(layout, emitter, labels,
                        retained_devices: retained_devices(layout))
    end

    # ラベルを保持クラスにするデバイス
    #
    # **GX Works2 は見ません。** ラッチした領域のラベルを `VAR_GLOBAL` に
    # しても変換が通るので、Q では分ける必要がありません。
    def retained_devices(_layout) = []

    def labels = @labels ||= {}

    # 型を合わせてから出す
    #
    # **GX Works2 は型をまたぐ代入も比較も通しません。** KV は黙って広げて
    # くれたので、命令の定義には整数と実数を直に比べる箇所も、16 ビットを
    # 32 ビットへそのまま入れる箇所もあります。1 か所ずつ書き足すのは無理が
    # あるので、出来上がった文の両辺を見て狭いほうを広げます
    # (tools/melsec_types.rb)。
    def statement(text)
      types.coerce(super)
    end

    def types = @types ||= MelsecTypes.new(labels, device_set)

    # 段階 1 — 整数・分岐・ループ・デバイスの読み書き
    #
    # **新しい機種は段階を追って育てます** (doc/melsec.md)。メソッド・ブロック・
    # 配列・ハッシュ・文字列は段階 2 以降です。外した命令は「未知のオペコード」で
    # 止まるので、使ったプログラムが静かに壊れることはありません。
    STAGE1 = %i[
      OP_NOP OP_EXT2 OP_MOVE OP_LOADL OP_LOADI OP_LOADINEG OP_LOADI__1
      OP_LOADI_0 OP_LOADI_1 OP_LOADI_2 OP_LOADI_3 OP_LOADI_4 OP_LOADI_5
      OP_LOADI_6 OP_LOADI_7 OP_LOADI16 OP_LOADI32
      OP_LOADNIL OP_LOADSELF OP_LOADT OP_LOADF
      OP_GETGV OP_SETGV OP_GETIV OP_SETIV OP_GETIDX OP_SETIDX
      OP_JMP OP_JMPIF OP_JMPNOT OP_JMPNIL
      OP_ADD OP_ADDI OP_SUB OP_SUBI OP_MUL OP_DIV
      OP_EQ OP_LT OP_LE OP_GT OP_GE
      OP_RETURN OP_STOP
    ].freeze

    # ステージ 2 — メソッドとブロック
    #
    # `def` と `10.times { }` が動くようになります。**配列・ハッシュ・文字列は
    # まだ**なので、それらを触ると「未知のオペコード」で止まります。
    #
    # `OP_TCLASS` と `OP_LOADSYM` と `OP_DEF` は `def` の出力に混ざります。
    # `OP_SCLASS` はクラスメソッド (`def self.`) の定義先です。
    # `OP_GETUPVAR` / `OP_SETUPVAR` はブロックの外側の変数を触ります。
    # `OP_GETCV` / `OP_SETCV` はクラス変数です。**クラスが無いと意味が
    # 無い**のでここに置きます。中身は持たず `OP_GETGV` / `OP_SETGV` の
    # 枝へ落ちるだけです (`OP_GETIV` と同じ形)。
    STAGE2 = %i[
      OP_SSEND OP_SSENDB OP_SEND OP_SENDB OP_ENTER OP_BREAK
      OP_BLOCK OP_METHOD OP_DEF OP_TCLASS OP_LOADSYM
      OP_CLASS OP_GETCONST OP_EXEC OP_SCLASS
      OP_GETCV OP_SETCV
      OP_GETUPVAR OP_SETUPVAR
    ].freeze

    # ステージ 3 — 配列・ハッシュ・文字列
    #
    # **作る側の命令だけです。** `push` や `length` や `keys` といったメソッドは
    # ステージ 2 で `OP_SEND` を入れた時点で乗っています (組み込みメソッドの
    # 振り分けが丸ごと出るため)。だから 6 個で足ります。
    STAGE3 = %i[OP_SETCONST OP_ARRAY OP_ARRAY2 OP_STRING OP_STRCAT OP_HASH].freeze

    # この機種に載せる命令
    #
    # **段を追って増やしてきました** ([ロードマップ](../doc/roadmap.md))。一度に
    # 全部書き上げてから初めて動かすと、機種差がまとめて降ってきます。実際
    # ステージ 2 で、KV との指し方の違いに由来する穴が 2 つ出ました。
    #
    # いまは全部載っています。**段の区切りは記録として残します。**
    STAGES = (STAGE1 + STAGE2 + STAGE3).freeze

    def select_opcodes(opcodes)
      opcodes.select { |op| STAGES.include?(OpcodeTable::MRUBY_OPCODES[op.code]&.first) }
    end

    # ラベルと構造体の一覧
    #
    # **三菱はデバイスを直に指せない場所があります。** 添字を付けた
    # 構造体の配列で書くので、その定義を先に登録しておく必要があります。
    # 生成コードが指したものをそのまま出すので、手で写す手間も食い違いも
    # ありません。
    # **三菱の INT は符号付きです** (-32768〜32767)。65535 は入りません
    def word_sentinel = 32_767

    # **上限が無いので 1 本にまとめます。** 組分けは入れ子にして残します
    # (担当外の組を比較 1 回で飛ばせるのは速度に効くため)
    def splits_scripts? = false

    # **キーエンスの種別は三菱にありません。** 名前も番号の数え方も違います
    def base_device_set = DeviceSet.melsec

    # 三菱の表に T / C は無いので、外すものもありません
    def unsupported_devices = []

    # 中身の無い分岐を埋める
    #
    # **GX Works2 は文の無い分岐を通しません。** KV スクリプトでも KV-X500 の
    # ST でも通るので、生成器は `OP_NOP` や「ここへは来ない」の分岐を注釈だけで
    # 閉じています。そこに何もしない代入を 1 つ置きます。
    #
    # 置く文は tools/devices.rb が決めます (誰も読まない 1 語への代入)。
    def finish(source, devices)
      noop = statement(devices.noop_statement)
      lines = source.split("\n")
      opened = nil
      filled = []
      lines.each do |line|
        code = line.split("(*").first.to_s.strip
        if opened && closes_block?(code)
          filled << "#{opened}#{noop}"
        end
        opened = nil if !code.empty? && !opens_block?(code)
        opened = "#{line[/\A */]}  " if opens_block?(code)
        filled << line
      end
      filled.join("\n")
    end

    # ラベルと構造体は CSV で取り込みます
    #
    # **貼り付けより確実です。** 表への貼り付けは列の数え方が版で変わり、
    # 構造体は別の画面になります。UTF-16LE なので書き出すときに変換します。
    def companion_files(devices)
      files = { "Global.csv" => devices.label_csv(label_columns) }
      devices.structure_definitions.each do |name, _members|
        files["#{name}.csv"] = devices.structure_csv(name, structure_columns)
      end
      files.merge("faruby_labels.md" => label_document(devices))
    end

    # CSV の列。**版で数も並びも違います**
    #
    # GX Works2 は 11 列、GX Works3 は 28 列です。見出しの名前で値を置くので、
    # ここを差し替えるだけで済みます。
    def label_columns
      %w[クラス ラベル名 データ型 定数値 デバイス アドレス コメント 備考
         システムラベルの関連 システムラベル名 属性]
    end

    def structure_columns = %w[ラベル名 データ型 定数値 コメント]

    private

    # 先頭デバイスを手で設定するラベル
    def structure_label_rows(devices)
      devices.structure_labels.map { |name, device| "| `#{name}` | `#{device}` |" }.join("\n")
    end

    def opens_block?(code) = code.end_with?("THEN") || code.end_with?("DO") || code == "ELSE"
    def closes_block?(code) = code.start_with?("ELSIF", "END_") || code == "ELSE"

    # ラベルの手順に出す固定領域の配列の型 (配置を変えても古くならないように)
    def fixed_word_type(devices)
      "ARRAY [0..#{devices.layout.fixed_instance_size - 1}] OF INT"
    end

    def label_document(devices)
      structures = devices.structure_definitions.map { |name, members|
        rows = members.map { |member, type| "| #{member} | #{devices.japanese_type(type)} |" }
        "### #{name}\n\n| メンバ | データ型 |\n|---|---|\n#{rows.join("\n")}\n"
      }
      <<~TEXT
        # faRuby のラベル (#{model})

        `rake vm_core` が生成します。手で編集しないでください。

        ## 手順

        1. 構造体の CSV を取り込みます (`VMSLOTT.csv` `VMSLOTFT.csv` `VMSLOTWT.csv`)
        2. `Global.csv` を取り込みます
        3. **構造体の配列 #{devices.structure_labels.size} つに先頭デバイスを設定します** (下の表)

        **構造体を先に取り込みます。** ラベルの型の欄が構造体名を指すためです。

        **3 は取り込むたびに毎回です。** 取り込みで先頭デバイスが消えます
        (実機で確認済み)。ラベルを 1 つ足しただけでも、6 つを設定し直す
        ことになります。

        **配列は中身の分だけ宣言してあります。** `#{devices.class::FIXED_WORD}` は
        `#{fixed_word_type(devices)}` で、ファイルレジスタより小さいのは意図した
        とおりです。GX Works2 は添字付きのアクセスを**「先頭 + 要素数」を基準に**
        組み立てるので、端まで宣言すると基準が実在せず OPERATION ERROR になります
        (実機で確認)。CSV のまま取り込んでください。

        ## 構造体の配列に先頭デバイスを設定する

        **ここだけ手作業で、取り込むたびに毎回です。** 構造体の先頭デバイスは
        別画面が持っていて、CSV の欄には入りません。取り込むと消えるので、
        そのつど設定し直します。

        | ラベル | 先頭デバイス |
        |-------|------------|
        #{structure_label_rows(devices)}

        **同じデバイスに重ねます。** 値が 32 ビット整数か実数か 16 ビット 2 つかは
        実行時にしか決まらないためです。重なっているのは意図したとおりです。

        ## 構造体

        faRuby のスロットは 4 ワード (タグ 1 + 値 2 + 予備 1) です。**同じ
        4 ワードを 3 通りに見ます。** 値が 32 ビット整数か実数か 16 ビット
        2 つかは実行時にしか決まらないので、重ねて割り付けます。

        #{structures.join("\n")}
      TEXT
    end
  end

  # 三菱 MELSEC iQ-R の ST (GX Works3)
  #
  # **デバイスの種別は Q と同じ**です (D / W / R / ZR / M / L / B / X / Y)。
  # 違うのはエンジニアリングツールで、ラベルの書式と PLC 側の設定が変わります。
  #
  # **書き方は Q から始めます。** 実機で確かめた性質 (doc/melsec.md) の多くは
  # 同じ MELSEC なので通るはずで、違うところは変換のエラーが教えてくれます。
  # Q のときもその進め方で 6 つの穴を 1 つずつ潰しました。
  class MelsecIqrDialect < MelsecDialect
    def model = "iQ-R"
    def name = "ST (GX Works3)"

    # **可変領域 (D) も固定領域 (ZR) もラッチです** (実機で確認済み)。
    #
    # PLC パラメータの保存領域設定で D をラッチにしたので、そこに割り付けた
    # ラベルも保持クラスでないと変換が通りません。**特殊リレー (SM) は
    # 入れません** — ラッチの範囲ではなく、システムが持つデバイスです。
    def retained_devices(layout) = [layout.device_name, layout.fixed_device_name]

    # GX Works3 は列が増え、並びも違います
    def label_columns
      ["クラス", "ラベル名", "データ型", "定数", "初期値", "割付け(デバイス/ラベル)",
       "アドレス", "コメント", "コメント2", "コメント3", "コメント4", "コメント5",
       "Japanese/日本語", "English", "Chinese Simplified/简体中文", "Korean/한국어",
       "Chinese Traditional/繁體中文", "German/Deutsch", "Italian/Italiano",
       "Reserved1", "Reserved2", "Reserved3", "Reserved4", "備考",
       "システムラベルの関連", "システムラベル名", "属性", "外部機器からのアクセス"]
    end

    def structure_columns = label_columns[0...-1]
  end

  class Dialect
    # 対応している機種。**増やすときはここに足すだけ**で、生成 (`rake vm_core`)
    # も設定の `models:` もこの一覧から決まります。
    CLASSES = [KvsDialect, StDialect, MelsecDialect, MelsecIqrDialect].freeze
  end
end
