# frozen_string_literal: true

require "minitest/autorun"

require_relative "../tools/vm_constants"
require_relative "../tools/memory_layout"
require_relative "../tools/opcode_table"
require_relative "../tools/kvs_generator"

# KV スクリプト生成器のテスト
class TestKvsGenerator < Minitest::Test
  include FaRuby::VmConstants

  # テストは既定レイアウト (faruby_default.yml) を使う。
  # 利用者の faruby.yml に影響されないようにするため。
  def layout = FaRuby::MemoryLayout.default

  # 生成コードに現れるデバイス名は配置から決まるため、テストも配置から導く。
  # 生成コードはブロック相対 (EM7:Z9) なので、テストも emitter 経由で組み立てる。
  def emitter      = @emitter ||= FaRuby::KvsEmitter.new(layout: layout)
  def operand(name) = emitter.operand(name)
  def pc           = emitter.pc
  def indexed_base = emitter.indexed_base
  def opcode_var   = emitter.opcode

  # PC を1つ進める行の出現回数を数える
  def count_pc_increments(body)
    body.scan(/#{Regexp.escape("#{pc} = #{pc} + 1")}/).size
  end

  PLC_DIR = File.expand_path("../plc/keyence/KV-5000", __dir__)

  def setup
    @source = FaRuby::KvsGenerator.new.source
  end

  def init_source = @init_source ||= FaRuby::KvsGenerator.new.init_source

  # コード行 (コメント・空行を除く)
  def code_lines(text)
    text.lines.map(&:rstrip).reject { |l| l.strip.empty? || l.strip.start_with?("'") }
  end

  # シンボル種別を読んでから比べるまでに Z1 を書き替えていないこと
  #
  # **実機で ERROR=3 になりました。** `OP_GETCONST` に定数の枝を足したとき、
  # 種別を Z1 に読んだ直後に `reg_slot` がレジスタのアドレスを **同じ Z1**
  # へ置き、比較が種別ではなくアドレスを見ていました。クラス参照
  # (`Counter.new`) が全部落ちます。
  #
  # **シミュレータでは出ません。** Z を持たないので、どの Z に何が載って
  # いるかという話が丸ごと存在しません。生成コードを読むまで分からない形
  # なので、ここで読みます。アドレスが要るときは `global_reg_slot`
  # (Z2 を使う) を呼びます。
  # 隣り合う行で同じ Z を 2 回載せていないこと
  #
  # **実機が捕まえた不具合をここで捕まえます。** `slot_ref` の既定は
  # `[:reg, :a]` 以外すべて Z2 なので、**鍵を分けても Z は分かれません。**
  # `any?` でブロックの戻り値と答えの置き場を続けて載せたところ、後の方だけが
  # 残り、レシーバの型タグを見ていました (配列はいつも真なので `any?` が常に
  # 真)。シミュレータと三菱は添字で指すので出ません。
  #
  # **見るのは隣り合う 2 行だけです。** 枝をまたぐと「どちらか一方しか通らない」
  # 形 (IF と ELSE で同じ Z に別の値を入れる) が大量に引っかかります。
  # 自分を読んで書き直す形 (`Z7 = Z7 / 2`) も正しいので除きます。
  def test_隣り合う行で同じ_z_を載せ直していない
    lines = @source.lines.map(&:rstrip)
    dead = []
    lines.each_with_index do |line, i|
      m = line.match(/\A\s*Z(\d) = (.*)\z/)
      next unless m

      z = m[1]
      # 次の中身のある行 (コメントと空行は飛ばす)
      j = ((i + 1)...lines.size).find { |k| !lines[k].strip.empty? && !lines[k].match?(/\A\s*'/) }
      next unless j

      nxt = lines[j].match(/\A\s*Z#{z} = (.*)\z/)
      next unless nxt
      # 自分を読んで書き直すのは正しい
      next if nxt[1].match?(/\bZ#{z}\b/)

      dead << "#{i + 1} 行目で載せた Z#{z} を #{j + 1} 行目が読まずに潰しています:\n" \
              "  #{line.strip}\n  #{lines[j].strip}"
    end

    assert_empty dead, dead.join("\n")
  end

  def test_種別を読んでから比べるまでに_z1_を壊さない
    lines = @source.lines.map(&:rstrip)
    broken = []

    lines.each_with_index do |line, i|
      next unless line.match?(/Z1 = .*' シンボル種別/)

      # 次に Z1 を見る比較が来るまでの間に Z1 への代入が無いこと
      ((i + 1)...lines.size).each do |j|
        break if lines[j].match?(/\bZ1\b/) && lines[j].match?(/IF|ELSE IF/)

        if lines[j].match?(/^\s*Z1 = /)
          broken << "#{i + 1} 行目で読んだ種別を #{j + 1} 行目が潰しています: " \
                    "#{lines[j].strip}"
          break
        end
      end
    end

    assert_empty broken
  end

  # === コミット済みファイルとの一致 ===

  # 生成物は手で編集しない。編集された場合はここで検出する。
  # 直し方: tools/opcode_table.rb を修正して `rake vm_core` を実行する。
  def test_committed_files_match_generated_output
    FaRuby::KvsGenerator.new.generate.each do |name, content|
      path = File.join(PLC_DIR, name)
      assert_path_exists path, "plc/keyence/#{name} がありません。`rake vm_core` を実行してください。"
      assert_equal content.b, File.binread(path),
                   "plc/keyence/#{name} が生成結果と一致しません。" \
                   "手で編集した場合は tools/opcode_table.rb に反映して `rake vm_core` を実行してください。"
    end
  end

  # 群の数を変えると余りが出る。取り残しは KV Studio に古い中身を取り込む元になる
  def test_no_stale_scripts_are_left_behind
    generated = FaRuby::KvsGenerator.new.generate.keys
    on_disk = Dir[File.join(PLC_DIR, "vm_*.kvs")].map { |p| File.basename(p) }
    assert_empty on_disk - generated,
                 "生成しなくなったスクリプトが残っています。`rake vm_core` を実行してください。"
  end

  # ラダーに並べる順。**前口上と後始末はループの外、取り込みと群は内側**
  #
  # 名前で並べ替えれば置く順になること。取り込むときの取り違えを避けるため。
  def test_generate_returns_the_scripts_in_ladder_order
    files = FaRuby::KvsGenerator.new.generate
    groups = (1..FaRuby::KvsGenerator::DISPATCH_GROUPS).map { |i| "group#{i}" }
    # リセットハンドラが先頭。後ろだと要求のあったスキャンで命令が先に進む
    stems = ["init", "prologue", "instance", "fetch", *groups, "epilogue"]
    expected = stems.each_with_index.map { |stem, i| format("vm_%02d_%s.kvs", i + 1, stem) }

    assert_equal expected, files.keys
    assert_equal expected, files.keys.sort, "名前の順とラダーに置く順が食い違っている"
    files.each_value { |content| refute_empty content }
  end

  # リセットハンドラも生成物。配置に追従しないまま取り残されると
  # 無関係な領域をクリアしてしまう。
  def test_committed_init_matches_generated_output
    name = FaRuby::KvsGenerator.new.file_name("init")
    assert_equal init_source.b, File.binread(File.join(PLC_DIR, name)),
                 "plc/keyence/#{name} が生成結果と一致しません。`rake vm_core` を実行してください。"
  end

  def test_init_clears_the_register_file_of_the_current_layout
    from = emitter.block_offset(layout.reg_file_base)
    to   = emitter.block_offset(layout.reg_slot_addr(layout.max_regs) - 1)
    assert_includes init_source, "FOR Z#{FaRuby::KvsEmitter::Z_PRIMARY} = #{from} TO #{to}"
  end

  def test_init_resets_vm_state_of_the_current_layout
    assert_includes init_source, "#{emitter.pc} = 0"
    assert_includes init_source, "#{emitter.status} = #{VM_STOPPED}"
    assert_includes init_source, "IF #{emitter.state(layout.reset_req_addr)} = 1 THEN"
  end

  # === インスタンスループ ===

  # リセットハンドラは1本なので、自分でインスタンスを回す
  def test_the_reset_handler_loops_over_instances
    assert_includes init_source, "FOR Z#{FaRuby::KvsEmitter::Z_INSTANCE} = #{layout.base} " \
                                 "TO #{layout.last_origin} STEP #{layout.instance_size}"
  end

  # 本体のインスタンスループはラダーにある。**回数はスクリプトが渡し、
  # ブロック先頭は頭出しが 1 つずつ進める。**
  def test_the_ladder_is_told_how_many_instances_to_run
    z = "Z#{FaRuby::KvsEmitter::Z_INSTANCE}"
    assert_includes @source, "#{layout.device(layout.ladder_instances_addr)} = #{layout.instances}"
    assert_includes @source, "#{z} = #{layout.base - layout.instance_size}"
    assert_includes @source, "#{z} = #{z} + #{layout.instance_size}"
  end

  # 命令本体は1回だけ生成される (インスタンス数だけ複製しない)
  def test_opcode_bodies_are_not_duplicated_per_instance
    layout3 = FaRuby::MemoryLayout.new(base: layout.base, instances: 3)
    source3 = FaRuby::KvsGenerator.new(layout: layout3).source
    emitter3 = FaRuby::KvsEmitter.new(layout: layout3)

    assert_equal 1, source3.scan("IF #{emitter3.opcode} = 105 THEN").size
    assert_includes source3, "#{layout3.device(layout3.ladder_instances_addr)} = 3"
  end

  # ブロック内の位置は絶対アドレスではなくオフセット + Z9 で指す。
  # 絶対アドレスが残っていると instances > 1 でインスタンス0しか動かない。
  #
  # 例外は Z の退避・復元、ラダーへ渡す回数、そして経過時間とクロック
  # パルス。いずれもインスタンスループの外から触るため、絶対アドレスで指す。
  # 時間は VM ごとに違うものではないので、インスタンス 0 の場所を共有する。
  def test_state_is_addressed_relative_to_the_block
    clocks = FaRuby::MemoryLayout::CLOCK_OFFSETS.keys.flat_map do |period|
      [layout.clock_tag_addr(period), layout.clock_value_addr(period)]
    end
    allowed = FaRuby::KvsEmitter::USED_Z.map { |z| layout.z_save_addr(z) } +
              [layout.ladder_instances_addr, layout.ladder_steps_addr,
               layout.ticks_addr, layout.tick_prev_addr] + clocks
    offenders = code_lines(@source).select do |l|
      l.scan(/\b#{layout.device_name}(\d+)/).flatten.map(&:to_i)
       .any? { |n| n >= layout.base && !allowed.include?(n) }
    end
    assert_empty offenders,
                 "ブロック内を絶対アドレスで指している行があります " \
                 "(instances > 1 でインスタンス0しか動きません): #{offenders.first(3).inspect}"
  end

  # === 経過時間とクロックパルス ===
  #
  # **1 スキャンに 1 回だけ進めます。** ステップのループの中に置くと、
  # スキャンあたりの足し込みが命令数ぶんになってしまう。

  # 立ち上がりだけを数える。上がっている間ずっと足すと時間にならない
  def test_ticks_count_the_rising_edge_of_the_clock_pulse
    dialect = FaRuby::KvsDialect.new

    assert_equal "CR2004", dialect.tick_pulse, "いちばん細かいパルスを使う"
    assert_equal 10, dialect.tick_ms
    assert_includes @source, "IF #{dialect.tick_pulse} THEN"
    assert_includes @source, "IF #{emitter.tick_prev} = 0 THEN"
    assert_includes @source,
                    "#{emitter.ticks} = #{emitter.ticks} + #{dialect.tick_ms}"
  end

  # 進めるのはステップのループの外。**前口上は 1 スキャンに 1 回しか動かない**
  def test_ticks_advance_once_per_scan
    prologue = FaRuby::KvsGenerator.new.generate
                                   .fetch(FaRuby::KvsGenerator.file_name(1, "prologue", "kvs"))

    assert_includes prologue, "#{emitter.ticks} = #{emitter.ticks} + 10"
    assert_equal 1, @source.scan("#{emitter.ticks} = #{emitter.ticks} + 10").size
  end

  # パルスは値スロットに写す。**真偽値で読めるのはタグごと書くから**
  def test_every_clock_pulse_is_written_as_a_value_slot
    FaRuby::KvsDialect.new.clock_pulses.each do |period, device|
      assert_includes @source, "IF #{device} THEN", "#{period}ms"
      assert_includes @source, "#{emitter.clock_tag(period)} = #{TT_TRUE}", "#{period}ms"
      assert_includes @source, "#{emitter.clock_tag(period)} = #{TT_FALSE}", "#{period}ms"
    end
  end

  # === loop ===

  # `OP_SSENDB` は self をレシーバ位置に置いて `OP_SENDB` の枝へ落ちる前処理。
  # 別々に書くと組み込みメソッドの振り分けが 2 度展開される
  def test_ssendb_falls_into_sendb
    ssendb = FaRuby::OpcodeTable.lookup[0x2E]

    refute_nil ssendb, "OP_SSENDB が定義表に無い"
    assert_equal :OP_SSENDB, ssendb.name
    assert_equal 0x30, ssendb.enters, "OP_SENDB の枝へ落ちること"
  end

  # **前処理は互いに素通りするので、Z に覚えたアドレスを持ち越してはいけない。**
  #
  # 1 つ目が組み立てたスロットのアドレスを 2 つ目が使い回すと、組み立てる行が
  # 出ないまま参照だけが残る。実機で起きた — `OP_SSENDB` が self を写さず、
  # レシーバの型検査で止まった。**三菱では出ない** (添字で指すので行が無い)
  def test_each_prologue_builds_its_own_slot_addresses
    generator = FaRuby::KvsGenerator.new
    fetch = generator.generate.fetch(generator.file_name("fetch"))
    # **中身のある前処理だけが数に入る。** `OP_GETIV` のように落とすだけの
    # ものはスロットを触らないので、組み立てる行も出ない
    prologues = FaRuby::OpcodeTable.all.reject(&:branch?).select(&:body)

    assert_operator prologues.size, :>=, 2, "持ち越しが起きる形になっていない"
    # R[0] (self) のアドレスを組み立てる行が、前処理の数だけ出ていること
    assert_equal prologues.size, fetch.scan("= 0 + #{emitter.reg_offset}").size,
                 "前処理ごとにスロットのアドレスを組み立てていない"
  end

  # 中身を書かない前処理は、落とすだけの 3 行で済む
  def test_a_prologue_without_a_body_only_rewrites_the_opcode
    generator = FaRuby::KvsGenerator.new
    fetch = generator.generate.fetch(generator.file_name("fetch"))
    getiv = FaRuby::OpcodeTable.lookup.fetch(0x19)

    assert_nil getiv.body, "OP_GETIV に中身を書いている"
    assert_includes fetch, "IF #{emitter.opcode} = #{getiv.code} THEN"
    # 落ちる先は OP_GETGV。汎用グローバルと同じ枝を通る
    assert_equal 0x15, getiv.enters
  end

  # === 配列プールの確保 ===
  #
  # **確保は alloc_* ヘルパーだけが書きます。** 以前は 9 箇所が同じ 3 行を
  # 持っていて、回収 (GC) を入れるなら 9 箇所に同じものを展開することに
  # なっていました (doc/gc.md)。散らばり直すと気づけないので、生成器の
  # ソースを見て 1 箇所に留まっていることを確かめます。

  GENERATOR_SOURCE = File.read(File.expand_path("../tools/kvs_generator.rb", __dir__),
                               encoding: "utf-8")

  # 4 つの内訳 — 増えたら確保かGCの外に検査が漏れた疑い
  #
  #   alloc_check   順に渡すぶんが尽きたか / 空き表が尽きたか /
  #                 走査しても無かったか
  #   gc_take_free  まだ見つかっていないか
  def test_プールの上限検査は_alloc_と_gc_のヘルパーだけが書く
    checks = GENERATOR_SOURCE.lines.grep(/>= \#\{layout\.max_arrays\}/)

    assert_equal 4, checks.size,
                 "上限の検査がヘルパーの外にあります。確保を増やすときは " \
                 "alloc_check を通してください (doc/gc.md):\n#{checks.join}"
  end

  # **走査は確保のたびではありません。** 前の走査が残した空き表から配り、
  # 配り切ったときに初めてもう一度走査します。ここが逆に戻ると、`ARRAY_SP`
  # が上限に張り付いた後の確保が**毎回全走査**になります (実機で 1 スキャンが
  # 5-10 倍。doc/gc.md)。
  def test_確保は空き表を先に見る
    body = GENERATOR_SOURCE[/\n    def alloc_check.*?\n    end\n/m]

    refute_nil body, "alloc_check が見つかりません"
    assert_operator body.index("gc_take_free"), :<, body.index("collect_pool"),
                    "走査が空き表より先に来ています (確保ごとに全走査)"
    assert_equal 2, body.scan("gc_take_free").size,
                 "空き表から配るのは 2 回 (そのまま / 走査してもう一度)"
    assert_equal 1, body.scan("collect_pool").size, "走査は 1 回だけ"
  end

  # **しおりを書くのは 3 箇所だけです。**
  #
  #   vm_init       空き表は空 (走査するまで配らない)
  #   collect_pool  走査のあと先頭へ戻す
  #   gc_take_free  配ったら次へ進める
  #
  # **配った枠に印は立てていません。** しおりが戻らないことが「二度配らない」
  # の中身なので、ここが増えると生きている枠をもう一度配る道ができます。
  def test_しおりを書くのは初期化と走査と配りだけ
    writes = GENERATOR_SOURCE.lines.grep(/line "\#\{gc_cursor\} = /)

    assert_equal 3, writes.size,
                 "しおりを書く行が増えています (doc/gc.md):\n#{writes.join}"
  end

  # **電源投入とリセットのしおりは「空き表は空」です。** 走査する前に配ると、
  # 消えていない印を空き表と読んで**生きている枠を配ります。**
  def test_初期化のしおりは空き表が空
    body = GENERATOR_SOURCE[/\n    def reset_to_top_irep.*?\n    end\n/m]

    refute_nil body, "reset_to_top_irep が見つかりません"
    assert_match(/\#\{gc_cursor\} = \#\{layout\.max_arrays\}/, body,
                 "しおりの初期化が「空き表は空」になっていません")
  end

  # **ARRAY_SP を書くのは 2 箇所だけです。**
  #
  #   alloc_bump  順に渡したぶんだけ 1 つ進める
  #   vm_init     読み込み時に 0 へ戻す
  #
  # ハッシュも 2 回確保に直したので、`alloc_bump` を 2 回呼ぶだけになりました。
  # ここが増えると「誰がプールを進めたか」が追えなくなります。
  def test_ARRAY_SP_を進めるのは確保と初期化だけ
    writes = GENERATOR_SOURCE.lines.grep(/line "\#\{array_sp\} = /)

    assert_equal 2, writes.size,
                 "ARRAY_SP を書く行が増えています。確保は alloc_commit を " \
                 "通してください (doc/gc.md):\n#{writes.join}"
  end

  # === エンジニアリングツールの文字集合 ===
  #
  # **生成物は windows-31j に収まる文字だけで書きます。** KV Studio の
  # ニーモニック書き出しがこの文字集合なので、入らない文字は `?` になって
  # 戻ります。すると `rake transfer` が毎回「違い」と言い、**取り込み漏れを
  # 見つける役に立たなくなります。**
  #
  # 実際に em ダッシュ (U+2014) でそうなりました。Shift_JIS にあるのは
  # U+2015 のほうで、見た目が似ているだけに気づきにくいところです。
  # 直すのは簡単ですが、**気づけるかどうかが問題**なのでテストにします。
  #
  # **キーエンスだけです。** 三菱はニーモニックの照合が無く、GX Works の
  # ラベル CSV は中国語・韓国語の見出しを持つ UTF-16 なので、同じ縛りを
  # かけると見出しそのものが引っかかります。
  def test_生成物は_windows31j_に収まる
    %w[KV-5000 KV-X500].each do |model|
      generator = FaRuby::KvsGenerator.new(dialect: FaRuby::Dialect.for(model))
      generator.generate.each do |name, content|
        content.each_line.with_index(1) do |line, number|
          line.encode("windows-31j")
        rescue Encoding::UndefinedConversionError => e
          flunk "#{model} #{name}:#{number} に windows-31j へ入らない文字が " \
                "あります (#{e.error_char.inspect}):\n  #{line}"
        end
      end
    end
  end

  # 生成されるコードの側。**9 箇所ぶん出ていることは変わりません**
  def test_上限検査は確保のたびに展開される
    checks = @source.scan(/#{Regexp.escape("#{emitter.state(layout.array_sp_addr)} >= #{layout.max_arrays}")}/)

    assert_operator checks.size, :>=, 8,
                    "確保の場所で上限を見ていない。ヘルパーに寄せても展開は要る"
  end

  # loop は上限が無い。**break でしか終わらない**
  def test_loop_skips_the_limit_check
    kind = emitter.frame_kind

    assert_includes @source, "IF #{kind} = #{FaRuby::MemoryLayout::FRAME_KIND_LOOP} THEN",
                    "上限の比較を飛ばす枝が無い"
    assert_includes @source, "#{kind} = #{FaRuby::MemoryLayout::FRAME_KIND_LOOP}",
                    "反復フレームに loop の種別を書いていない"
  end

  # === 電源投入後の再始動 ===

  # **実行中のまま電源が切れたものだけ、先頭から走らせ直す。**
  #
  # 停止・完了・エラーで切れたものは止めたままにします。走らせ直すかどうかを
  # 設定ではなく状態で決めているので、この 2 段の枝がその判断そのものです。
  def test_the_init_restarts_only_what_was_running
    code = code_lines(init_source)
    first_scan = code.index { |l| l.include?("IF #{FaRuby::KvsDialect.new.first_scan_pulse} THEN") }

    refute_nil first_scan, "初回スキャンの枝が無い"
    assert_includes code[first_scan + 1], "IF #{emitter.status} = #{VM_RUNNING} THEN",
                    "実行中だったかどうかを見ていない"
    assert_includes code.join("\n"), "#{emitter.status} = #{VM_RUNNING}",
                    "初期化したあと実行中へ戻していない"
  end

  # **電源が切れる前のリセット要求は捨てる。**
  #
  # 残すと、走らせ直した直後に下の枝が初期化して止めてしまいます。
  def test_the_init_drops_a_reset_request_from_before_the_power_cut
    code = code_lines(init_source)
    first_scan = code.index { |l| l.include?("IF #{FaRuby::KvsDialect.new.first_scan_pulse} THEN") }
    # 初回スキャンの枝の中 (次の END IF まで) で要求を落としていること
    inside = code[first_scan..].take_while { |l| !l.strip.start_with?("IF #{emitter.state(layout.reset_req_addr)}") }

    assert_includes inside.join("\n"), "#{emitter.state(layout.reset_req_addr)} = 0",
                    "初回スキャンの枝でリセット要求を落としていない"
  end

  # **汎用グローバル変数も潰す。** 残すと設備の状態と食い違う
  #
  # `$timer1` のように覚えておいた値が電源を切る前の値のままになり、先頭から走らせ直す
  # 意味が無くなります。`load` が 0 初期化するのと揃えました。
  def test_the_reset_clears_the_general_globals
    last = layout.general_global_slot_addr(layout.max_globals) - 1

    assert_includes init_source,
                    "FOR Z1 = #{layout.offset_of(layout.general_global_base)} + Z9 " \
                    "TO #{layout.offset_of(last)} + Z9",
                    "汎用グローバル変数を潰していない"
  end

  # R[0] はトップレベルの self。**mruby は OP_LOADSELF を書かない**
  def test_the_reset_sets_the_top_level_self
    assert_includes init_source, "= #{TT_OBJECT}",
                    "リセットで R[0] を self に戻していない"
  end

  # 実行判定は各インスタンスの STATUS を見る
  def test_each_instance_checks_its_own_status
    assert_includes @source, "IF #{emitter.status} = #{VM_RUNNING} THEN"
  end

  # 命令ループの回数も各インスタンスの設定に従う。**ラダーの FOR は途中で
  # 抜けられないため、走らないインスタンスは 0 を渡して丸ごと飛ばす。**
  def test_step_loop_uses_the_instance_own_settings
    steps = layout.device(layout.ladder_steps_addr)
    assert_includes @source, "#{steps} = #{emitter.state(layout.steps_per_cycle_addr)}"
    assert_includes @source, "#{steps} = 0"
  end

  # 止まった後は残りのステップを空回りさせる。**群のスクリプトは
  # ラダーの FOR の中で必ず呼ばれるため、番号で素通りさせるしかない。**
  def test_a_stopped_vm_parks_the_opcode_outside_every_group
    sentinel = FaRuby::KvsGenerator::UNREACHABLE_OPCODE
    dispatch = emitter.state(layout.dispatch_addr)
    assert_includes @source, "IF #{emitter.status} <> #{VM_RUNNING} THEN"
    assert_includes @source, "#{dispatch} = #{sentinel}"

    generator = FaRuby::KvsGenerator.new
    generator.send(:dispatch_groups).each_index do |i|
      assert_operator generator.send(:group_range, i).last, :<, sentinel,
                      "群の範囲が空き番号に届いている"
    end
  end

  # 群は上限だけを見る。**手前の群が実行したら番号を潰す**ので、
  # 後ろの群は比較 1 回で素通りできる。潰すのは本体より先でなければ
  # ならない (本体は BREAK することがあり、後ろに置くと通らない)。
  def test_a_group_clears_the_number_before_running_its_body
    dispatch = emitter.state(layout.dispatch_addr)
    generator = FaRuby::KvsGenerator.new
    files = generator.generate

    generator.send(:dispatch_groups).each_index do |i|
      body = files.fetch(generator.file_name("group#{i + 1}"))
      range = generator.send(:group_range, i)

      assert_includes body, "IF #{dispatch} <= #{range.last} THEN"
      refute_includes body, "IF #{dispatch} >= ", "下限まで見ている (比較が 1 回で済まない)"

      clear = body.index("#{dispatch} = #{FaRuby::KvsGenerator::UNREACHABLE_OPCODE}")
      first_opcode = body.index("IF #{opcode_var} = ")
      refute_nil clear, "群 #{i + 1} が番号を潰していない"
      assert_operator clear, :<, first_opcode, "群 #{i + 1} は本体より先に潰すこと"
    end
  end

  # **実装していない番号が群と群の間に落ちると、どのスクリプトも拾わずに
  # 素通りする。**1 本の連なりだったころは次の組の ELSE が拾っていた。
  # 番号は 0 から最大まで途切れなく、どこかの群が担当していなければならない。
  def test_every_opcode_number_belongs_to_exactly_one_group
    generator = FaRuby::KvsGenerator.new
    ranges = generator.send(:dispatch_groups).each_index.map { |i| generator.send(:group_range, i) }

    assert_equal 0, ranges.first.first, "0 番から始まっていない"
    ranges.each_cons(2) do |a, b|
      assert_equal a.last + 1, b.first, "#{a.last} と #{b.first} の間に抜けがある"
    end
    assert_equal generator.send(:max_opcode), ranges.last.last, "最大の番号まで届いていない"
  end

  # 範囲から外れた番号は取り込みがエラーにする。素通りさせない
  def test_numbers_beyond_the_last_group_are_reported
    max = FaRuby::KvsGenerator.new.send(:max_opcode)
    assert_includes @source, "IF #{emitter.opcode} > #{max} THEN"
    assert_includes @source, "#{emitter.status} = #{VM_ERROR}"
  end

  # 命令を打ち切る BREAK が、本体の中の FOR に捕まっていないこと
  #
  # **中の BREAK はその FOR を抜けるだけで、命令を打ち切れません。**
  # エラーを書いてもそのまま走り続けます。これまでに 2 度踏んでいます
  # (文字列のデバイス書き込みと、配列のデバイス書き込み)。
  #
  # 群のスクリプトは本体全体を `FOR ... TO 1` で包んでいるので、打ち切りの
  # BREAK は深さ 1 に現れます。深さ 2 以上は本体の中のループに捕まっています。
  def test_no_break_is_trapped_inside_a_loop
    offenders = FaRuby::KvsGenerator.new.generate.flat_map do |name, content|
      next [] unless name.include?("group")

      depth = 0
      content.split("\n").each_with_index.filter_map do |line, i|
        text = line.strip
        depth += 1 if text.start_with?("FOR ")
        depth -= 1 if text == "NEXT"
        "#{name}:#{i + 1} (深さ #{depth})" if text == "BREAK" && depth > 1
      end
    end
    assert_empty offenders.first(5),
                 "本体の中の FOR に捕まった BREAK があります。検査を FOR の外に出すか、" \
                 "呼ぶ側が確かめていることにして BREAK を出さないでください"
  end

  # BREAK はスクリプトの中で FOR と対になっていなければならない。
  # ステップのループはラダーにあるので、命令を打ち切る BREAK は
  # 1 回だけ回るループで受ける。
  def test_every_group_wraps_its_body_so_break_has_a_partner
    files = FaRuby::KvsGenerator.new.generate
    files.each do |name, content|
      next unless name.start_with?("vm_group")

      next unless content.include?("BREAK")

      assert_includes content, "FOR #{emitter.state(layout.loop_counter_addr)} = 1 TO 1",
                               "#{name} の BREAK に相手がいない"
    end
  end

  # === Z レジスタの退避・復元 ===

  # Z はラダーと共有する資源なので、faRuby の実行前後で内容が変わってはいけない
  def test_used_z_registers_are_saved_and_restored
    FaRuby::KvsEmitter::USED_Z.each do |z|
      save = layout.device(layout.z_save_addr(z))
      assert_includes @source, "#{save} = Z#{z}", "Z#{z} が退避されていない"
      assert_includes @source, "Z#{z} = #{save}", "Z#{z} が復元されていない"
    end
  end

  # 退避は命令ごとではなく1スキャンにつき1回
  def test_z_is_saved_once_per_scan
    z = FaRuby::KvsEmitter::Z_PRIMARY
    save = layout.device(layout.z_save_addr(z))
    assert_equal 1, @source.scan("#{save} = Z#{z}").size
    assert_equal 1, @source.scan("Z#{z} = #{save}").size
  end

  # 宣言していない Z を使っていないこと (退避漏れになる)
  # 判定はコード行のみ。コメントは使えない Z にも言及するため。
  def test_no_undeclared_z_registers_are_used
    used = code_lines(@source).join("\n").scan(/\bZ(\d+)\b/).flatten.map(&:to_i).uniq.sort
    unexpected = used - FaRuby::KvsEmitter::USED_Z
    assert_empty unexpected,
                 "USED_Z に無い Z レジスタを使っています (退避されません): " \
                 "#{unexpected.map { |z| "Z#{z}" }.join(', ')}"
  end

  # 退避先が VM 状態領域に収まっていること
  def test_z_save_area_fits_in_the_vm_state_region
    last = layout.z_save_addr(FaRuby::KvsEmitter::USED_Z.last)
    assert_operator last, :<, layout.reg_file_base
  end

  # 退避先とレジスタファイル等が重ならないこと
  def test_z_save_area_does_not_collide_with_other_state
    others = [layout.pc_addr, layout.status_addr, layout.error_addr,
              layout.step_count_addr, layout.step_count_addr + 1,
              layout.steps_per_cycle_addr, layout.current_opcode_addr,
              layout.operand_a_addr, layout.operand_b_addr, layout.operand_c_addr,
              layout.bytecode_len_addr, layout.nregs_addr, layout.nlocals_addr,
              layout.reset_req_addr, layout.num_symbols_addr,
              layout.temp32_addr, layout.temp32_addr + 1, layout.loop_counter_addr]
    saves = FaRuby::KvsEmitter::USED_Z.map { |z| layout.z_save_addr(z) }
    assert_empty(saves & others, "Z の退避先が他の VM 状態と重なっています")
  end

  # === 型サフィックスの位置 (過去に91箇所で誤っていた) ===

  # 正: EM0.L:Z1  /  誤: EM0:Z1.L (16ビットアクセスに退化する)
  def test_no_suffix_after_index_register
    bad = code_lines(@source).grep(/[A-Z]+\d*:Z\d+\.[SULDF]\b/)
    assert_empty bad,
                 "型サフィックスがインデックスレジスタの後ろに付いています " \
                 "(16ビットアクセスに退化します): #{bad.first(3).inspect}"
  end

  def test_register_access_uses_device_side_suffix
    assert_includes @source, "#{layout.device_name}#{SLOT_VALUE_OFFSET}.L:Z1"
    assert_includes @source, "#{layout.device_name}#{SLOT_VALUE_OFFSET}.L:Z2"
  end

  # === 値スロットのアドレス計算 ===

  # Z はスロット先頭を指し、タグと値の両方を1本で扱う
  #
  # 先頭は定数ではなく VM 状態から引く。irep が複数になり、呼び出しごとに
  # レジスタ窓もずれるため、アドレスを焼き込めなくなった。
  def test_register_address_points_at_the_slot_head
    assert_includes @source, "Z1 = #{operand(:a)} * #{SLOT_WORDS} + #{emitter.reg_offset}"
  end

  def test_pool_address_points_at_the_slot_head
    assert_includes @source, "Z2 = #{operand(:b)} * #{SLOT_WORDS} + #{emitter.pool_offset}"
  end

  # 1本の Z でタグ (先頭) と値 (先頭+1) を指す
  def test_slot_reference_covers_tag_and_value
    slot = emitter.reg_slot(:a)
    assert_equal "#{layout.device_name}#{SLOT_TYPE_OFFSET}:Z1", slot.tag
    assert_equal "#{layout.device_name}#{SLOT_VALUE_OFFSET}.L:Z1", slot.value
  end

  def test_device_table_stride
    assert_includes @source, "Z3 = #{operand(:b)} * #{DEVICE_TABLE_STRIDE} + #{emitter.symbols_offset}"
  end

  # 実数の 0 除算では、代入先を書き換える前に符号を確定させる。
  #
  # 代入先は被除数と同じレジスタなので、低位ワードを消してから符号を見ると
  # 整数の 1-65535 が 0 になり、+Infinity が NaN になる。実機で確認した不具合。
  # シミュレータは Ruby の値で計算するため、この順序は生成コードでしか守れない。
  def test_float_division_by_zero_decides_the_sign_before_writing
    body = opcode_body(0x41)
    hi = "#{layout.device_name}#{SLOT_VALUE_OFFSET + 1}:Z1"

    assert_includes body, "#{hi} = #{emitter.scratch_lo}",
                    "上位ワードはスクラッチ経由で書く"
    refute_match(/#{Regexp.escape(hi)} = \d/, body,
                 "符号ごとに上位ワードを直接書くと、被除数を壊してから符号を見ることになる")
  end

  # 実数デバイスへ書くときは整数への変換を行わない。
  #
  # Infinity や NaN を整数へ変換すると浮動小数点フォーマット異常になるため、
  # 両方の形を先に作ると `$DM100F = 1.0 / 0` が PLC のエラーになる。
  def test_device_write_converts_only_what_it_uses
    body = opcode_body(0x16) # OP_SETGV
    to_int = "#{emitter.scratch32} = #{layout.device_name}#{SLOT_VALUE_OFFSET}.F:Z2"

    assert_includes body, to_int, "実数→整数の変換自体はある"
    width_branch = body.index("IF Z8 = #{ACCESS_F} THEN")
    refute_nil width_branch, "アクセス幅で先に分岐する"
    assert_operator width_branch, :<, body.index(to_int),
                    "整数への変換は .F 以外の枝の中だけで行う"
  end

  # === オペコードの網羅 ===

  def test_all_table_opcodes_are_emitted
    emitted = @source.scan(/IF #{Regexp.escape(opcode_var)} = (\d+) THEN/).flatten.map(&:to_i).sort.uniq
    assert_equal FaRuby::OpcodeTable.codes.sort, emitted
  end

  def test_unknown_opcode_falls_through_to_error
    assert_includes @source, "#{emitter.error} = #{opcode_var}"
  end

  # === オペランドフェッチが命令形式から生成されている ===

  # OP_MOVE (BB) は 1 バイトオペランドを 2 つ読む
  #
  # **b だけ 3 回目の読みを条件付きで持ちます。** mruby は b が 255 を超えると
  # `OP_EXT2` を前に置くので、旗が立っていたら 2 バイト目も読んで合成します
  # (立っていなければ 2 回で終わります)。
  def test_bb_format_fetches_two_bytes
    body = opcode_body(0x01)
    assert_equal 3, count_pc_increments(body)
    # バイトコードは固定領域 (FM) から読む
    fixed = emitter.fixed_indexed_base
    assert_includes body, "#{operand(:a)} = #{fixed}:Z1"
    assert_includes body, "#{operand(:b)} = #{fixed}:Z1"
    assert_includes body, "#{emitter.ext2} <> 0", "OP_EXT2 の旗を見る"
    assert_includes body, "#{operand(:b)} = Z3 * 256 + Z4", "2 バイト目と合成する"
  end

  # **旗は読み終わったら落とす。** 次の命令へ持ち越さない
  def test_the_ext2_flag_is_cleared_after_the_fetch
    assert_includes opcode_body(0x01), "#{emitter.ext2} = 0"
  end

  # OP_LOADI32 (BSS) は 1 バイト + 16ビット × 2 を読む
  def test_bss_format_fetches_byte_and_two_words
    body = opcode_body(0x0F)
    assert_equal 5, count_pc_increments(body)
    assert_includes body, "#{operand(:b)} = Z3 * 256 + Z4"
    assert_includes body, "#{operand(:c)} = Z3 * 256 + Z4"
  end

  # OP_NOP (Z) はオペランドを読まない
  def test_z_format_fetches_nothing
    refute_includes opcode_body(0x00), "#{pc} = #{pc} + 1"
  end

  # === デバイスアクセスの分岐 ===

  # ワードデバイス 3 種 × アクセス幅 4 種が生成される
  def test_device_dispatch_covers_all_widths
    body = opcode_body(0x15) # OP_GETGV
    %w[EM DM ZF].each do |dev|
      %w[S U L D].each do |suffix|
        assert_includes body, "#{dev}0.#{suffix}:Z6",
                        "#{dev} デバイスの .#{suffix} アクセスが生成されていない"
      end
    end
  end

  # ビットデバイスへの書き込みは TRUE / FALSE の代入
  #
  # 以前は `SET` / `RES` と 1 / 0 に分かれていましたが、代入に揃えました。
  # ST も同じ形で書けます。
  def test_writing_a_bit_device_assigns_true_or_false
    body = opcode_body(0x16) # OP_SETGV
    %w[R MR B LR].each do |dev|
      assert_includes body, "#{dev}0:Z6 = TRUE", "#{dev} を ON にする代入"
      assert_includes body, "#{dev}0:Z6 = FALSE", "#{dev} を OFF にする代入"
    end
    refute_includes body, "SET(", "SET / RES は使わない"
  end

  # **タイマ・カウンタの接点は書けません。** タイムアップ・カウントアップで
  # 決まるものなので、代入しようとすると KV Studio の変換が通りません。
  # 読み取りはできます。
  def test_a_timer_or_counter_contact_cannot_be_written
    write = opcode_body(0x16) # OP_SETGV
    read = opcode_body(0x15)  # OP_GETGV
    %w[T C].each do |dev|
      refute_includes write, "#{dev}0:Z6 = ", "#{dev} の接点に書こうとしている"
      assert_includes read, "IF #{dev}0:Z6 THEN", "#{dev} の接点は読める"
    end
    assert_includes write, "接点は書けない"
  end

  # ビットデバイスは幅の有無で経路が分かれる。
  # 無しなら個別ビット、有りなら整数 (MR 等はビット列、T / C は現在値)。
  def test_bit_devices_have_both_paths
    %w[MR R B LR T C].each do |dev|
      assert_includes @source, "#{dev}0:Z6", "#{dev} の個別ビットアクセス"
      assert_includes @source, "#{dev}0.L:Z6", "#{dev} の幅付きアクセス"
    end
  end

  def test_bit_access_is_selected_by_the_width
    assert_includes @source, "IF Z8 = #{ACCESS_BIT} THEN"
  end

  # === 定義表とエミッタの境界 ===

  # オペコード定義表には PLC 機種固有の名前を書かない。
  # 格納先の実体 (EM7 等) はエミッタが決め、表は e.operand(:b) 経由で参照する。
  # この境界を保っておくと、機種が増えたときにエミッタだけ差し替えられる。
  def test_opcode_table_has_no_device_names
    path = File.expand_path("../tools/opcode_table.rb", __dir__)
    offenders = File.readlines(path, encoding: "UTF-8").each_with_index.filter_map do |l, i|
      next if l.strip.start_with?("#")            # コメントは対象外
      next unless l =~ /\b(EM|DM|ZF|MR)\d+\b|\bZ\d+\b/

      "#{i + 1}: #{l.strip}"
    end

    assert_empty offenders,
                 "オペコード定義表に機種固有のデバイス名が直接書かれています。" \
                 "エミッタのアクセサ (operand / reg / scratch_lo 等) を使ってください:\n" +
                 offenders.join("\n")
  end

  # 逆に、デバイス構文はエミッタに集約されている
  #
  # **種別の表だけは別です** (tools/device_set.rb)。メーカーごとに違うもの
  # なので、生成器に書くと機種を増やすたびに生成器を触ることになります。
  def test_emitter_owns_device_syntax
    path = File.expand_path("../tools/kvs_generator.rb", __dir__)
    src = File.read(path, encoding: "UTF-8")
    assert_includes src, "OPERAND_NAMES"
    assert_includes src, "def word_devices"
    assert_includes src, "def bit_devices"

    code = src.split("\n").reject { |l| l.strip.start_with?("#") }
    offenders = code.each_with_index.filter_map do |line, i|
      "#{i + 1}: #{line.strip}" if line =~ /"(EM|DM|ZF|MR|LR)"/
    end
    assert_empty offenders.first(5), "種別の名前は tools/device_set.rb に置いてください"
  end

  # === 構造の健全性 ===

  def test_if_and_end_if_are_balanced
    lines = code_lines(@source)
    opens = lines.count { |l| l.strip.start_with?("IF ") }
    closes = lines.count { |l| l.strip == "END IF" }
    assert_equal opens, closes, "IF と END IF の数が一致しません"
  end

  def test_for_and_next_are_balanced
    lines = code_lines(@source)
    assert_equal lines.count { |l| l.strip.start_with?("FOR ") },
                 lines.count { |l| l.strip == "NEXT" }
  end

  # === KV Studio の上限 ===

  # 1 スクリプトの文字数。**取り込むまで分からないので、ここで見る**
  #
  # 超えると KV Studio が変換を拒む。字下げが全体の 4 割を占めるので、
  # 詰まってきたら刻みを狭めるのがいちばん安い。詳細は
  # doc/architecture.md の「KV Studio の変換上限」。
  SCRIPT_LIMIT = 264_144

  def test_the_scripts_fit_in_one_script
    FaRuby::KvsGenerator.new.generate.each do |name, source|
      assert_operator source.bytesize, :<=, SCRIPT_LIMIT,
                      "#{name} が 1 スクリプトの上限を超えている"
    end
  end

  # 余裕がどれくらい残っているかを目に見えるようにしておく
  #
  # **上限はスクリプトごとなので、いちばん大きいものだけを見る。**
  # 近づいたら群を増やして分け直せる (ラダーは箱を足すだけ)。
  def test_every_script_has_room_left
    largest = FaRuby::KvsGenerator.new.generate.max_by { |_, source| source.bytesize }

    assert_operator largest.last.bytesize, :<, SCRIPT_LIMIT * 95 / 100,
                    "#{largest.first} が上限の 95% を超えた。DISPATCH_GROUPS を増やすころ合い"
  end

  # 述語 3 つを 1 つの枝で受けていること
  #
  # **番号ごとに枝を開くと同じ 180 行が 3 つ並びます。** 中身は Z5 を見て
  # 答えを分ける同じコードなので、分ける意味がありません (まとめる前の
  # vm_09_group5 は 4302 行、まとめた後は 3910 行)。
  def test_述語は_1_つの枝で受ける
    source = FaRuby::KvsGenerator.new.generate.values.join

    assert_equal 1, source.scan(/ELSE IF Z5 >= #{FaRuby::VmConstants::METHOD_ANY_P} THEN/).size,
                 "述語の枝は 1 つだけ"
    FaRuby::VmConstants::PREDICATE_METHODS.each do |code|
      refute_match(/ELSE IF Z5 = #{code} THEN/, source,
                   "述語 #{code} が自分の枝を持っている (まとめ忘れ)")
    end
  end

  # `Z5 >= 29` が成り立つ前提。**述語は番号の末尾に 3 つ並んでいる**
  #
  # KV スクリプトに AND が無いため範囲は書けず、下限だけで受けています。
  # 番号を増やして末尾でなくなると、その番号が述語として扱われます。
  # 生成器も同じ前提を見て止まりますが、気付くのはここの方が早い。
  def test_述語の番号は末尾に_3_つ並んでいる
    codes = FaRuby::VmConstants::PREDICATE_METHODS

    assert_equal 3, codes.size
    assert_equal codes.min..codes.max, Range.new(*codes.minmax), "連続していること"
    assert_equal codes.max, FaRuby::VmConstants::METHOD_NAMES.keys.max,
                 "述語より大きいメソッド番号を作ってはいけない"
  end

  private

  # 指定オペコードの分岐本体を切り出す
  #
  # デバイス分岐の中のネストした ELSE で切れないよう、インデント幅で
  # 判定する。**幅は見つけた分岐そのものから読みます。**群ごとに
  # スクリプトが分かれ、包む IF の数が群によって違うためです
  # (0 番から始まる群だけ下限の判定が要らない)。
  def opcode_body(code)
    lines = @source.lines
    head = /\A( *)(ELSE )?IF #{Regexp.escape(opcode_var)} = #{code} THEN\z/
    start = lines.index { |l| l.rstrip =~ head }
    refute_nil start, "オペコード #{code} の分岐が見つからない"
    indent = lines[start].rstrip[head, 1]

    rest = lines[(start + 1)..]
    stop = rest.index do |l|
      s = l.rstrip
      s == "#{indent}ELSE" || s =~ /\A#{indent}ELSE IF #{Regexp.escape(opcode_var)} = \d+ THEN\z/
    end
    refute_nil stop, "オペコード #{code} の分岐の終端が見つからない"
    rest[0...stop].join
  end
end
