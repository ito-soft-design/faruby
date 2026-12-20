# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"

require_relative "../simulator/kv_vm_simulator"
require_relative "../tools/source_set"
require_relative "temp_dir"

# プログラムを複数のファイルに分ける
#
# **mruby に `require` はありません。** 代わりに `mrbc` が入力を複数受けると、
# 1 つ目の終わりで次のファイルを字句解析器に継ぎ足すので、**出来上がる .mrb は
# ソースを連結したものとバイト単位で同じ**になります。faRuby はその並びを
# プログラムの先頭の `# library:` 行から作ります (tools/source_set.rb)。
#
# **ここで一番大事なのは「無いファイルで止まること」です。** `mrbc` は開け
# ないファイルを警告だけで飛ばし、**終了コードは 0 のまま残りのファイルで
# .mrb を作ります**。呼ぶ側は `system` の真偽しか見ていないので、faRuby が
# 先に見ないと「定義の無いプログラムが黙って生成される」形になります。
class TestSourceSet < Minitest::Test
  include FaRuby::VmConstants

  MRBC_PATHS = [
    "C:/mruby-build/mruby/build/host/bin/mrbc.exe",
    File.expand_path("../../mruby/build/host/bin/mrbc.exe", __dir__),
    File.expand_path("../../mruby/build/host/bin/mrbc", __dir__),
  ].freeze

  COUNTER_LIB = <<~RUBY
    class Counter
      LIMIT = 9

      def initialize
        @n = 0
      end

      def tick
        @n = @n + 1
      end

      def value
        @n
      end
    end
  RUBY

  # --- 道具 ---

  # ファイルを並べて、メインのパスを返す
  def program(dir, main, files = {})
    files.each { |name, body| File.write(File.join(dir, name), body, encoding: "utf-8") }
    File.write(File.join(dir, "main.rb"), main, encoding: "utf-8")
    File.join(dir, "main.rb")
  end

  def names_of(paths) = paths.map { |path| File.basename(path) }

  def error_from(path)
    FaRuby::SourceSet.for_program(path)
    flunk "止まりませんでした"
  rescue FaRuby::CodegenError => e
    e.message
  end

  # --- 並び ---

  def test_宣言が無ければプログラム1本だけ
    Dir.mktmpdir do |dir|
      path = program(dir, "$DM100 = 1\n")
      assert_equal ["main.rb"], names_of(FaRuby::SourceSet.for_program(path))
    end
  end

  # **メインは最後です。** 連結と同じなので順は実行順で、定義が先に要ります
  def test_書いた順に並びメインが最後になる
    Dir.mktmpdir do |dir|
      path = program(dir, "# library: a.lib.rb\n# library: b.lib.rb\n",
                     "a.lib.rb" => "A = 1\n", "b.lib.rb" => "B = 2\n")
      assert_equal %w[a.lib.rb b.lib.rb main.rb],
                   names_of(FaRuby::SourceSet.for_program(path))
    end
  end

  # `# devices:` 行と同じ流儀。装置ごとのライブラリを並べて切り替えられます
  def test_二重のシャープで無効になる
    Dir.mktmpdir do |dir|
      path = program(dir, "# library: a.lib.rb\n## library: b.lib.rb\n",
                     "a.lib.rb" => "A = 1\n", "b.lib.rb" => "B = 2\n")
      assert_equal %w[a.lib.rb main.rb], names_of(FaRuby::SourceSet.for_program(path))
    end
  end

  def test_相対名はプログラムのあるフォルダから引く
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "parts"))
      path = program(dir, "# library: parts/a.lib.rb\n",
                     File.join("parts", "a.lib.rb") => "A = 1\n")
      assert_equal %w[a.lib.rb main.rb], names_of(FaRuby::SourceSet.for_program(path))
    end
  end

  def test_絶対パスでも書ける
    Dir.mktmpdir do |dir|
      other = File.join(dir, "far.lib.rb")
      File.write(other, "A = 1\n", encoding: "utf-8")
      path = program(dir, "# library: #{other}\n")
      assert_equal %w[far.lib.rb main.rb], names_of(FaRuby::SourceSet.for_program(path))
    end
  end

  # --- 止まるもの ---

  # **mrbc は無いファイルを黙って飛ばします。** ここが最後の砦です
  def test_見つからないファイルで止まる
    Dir.mktmpdir do |dir|
      path = program(dir, "# library: nope.lib.rb\n")
      message = error_from(path)
      assert_includes message, "分けたファイルが見つかりません"
      assert_includes message, "nope.lib.rb"
      assert_includes message, "main.rb"
    end
  end

  def test_同じファイルを2回並べると止まる
    Dir.mktmpdir do |dir|
      path = program(dir, "# library: a.lib.rb\n# library: ./a.lib.rb\n",
                     "a.lib.rb" => "A = 1\n")
      assert_includes error_from(path), "2 回あります"
    end
  end

  def test_メイン自身を並べると止まる
    Dir.mktmpdir do |dir|
      path = program(dir, "# library: main.rb\n")
      assert_includes error_from(path), "自身です"
    end
  end

  # **入れ子は辿りません。** 並ぶ順を宣言からそのまま読み取れるようにする
  # ためで、黙って無視するのではなく止めます
  def test_分けたファイルがさらに宣言していると止まる
    Dir.mktmpdir do |dir|
      path = program(dir, "# library: a.lib.rb\n",
                     "a.lib.rb" => "# library: b.lib.rb\nA = 1\n",
                     "b.lib.rb" => "B = 2\n")
      message = error_from(path)
      assert_includes message, "別のファイルを宣言しています"
      assert_includes message, "main.rb にまとめて"
    end
  end

  # 割り付け表はメインのものです。分けた方に書いても読まれません
  def test_分けたファイルの割り付け表の宣言で止まる
    Dir.mktmpdir do |dir|
      path = program(dir, "# library: a.lib.rb\n",
                     "a.lib.rb" => "# devices: line.devices.rb\nA = 1\n")
      message = error_from(path)
      assert_includes message, "`# devices:` 行があります"
      assert_includes message, "main.rb"
    end
  end

  # --- 実際に mrbc に通す ---

  def mrbc
    path = MRBC_PATHS.find { |p| File.executable?(p) }
    skip "mrbc not found" unless path
    path
  end

  # 宣言どおりに並べて mrbc に渡し、シミュレータで値を見る
  def run_split(main, files)
    compiler = mrbc
    Dir.mktmpdir do |dir|
      path = program(dir, main, files)
      mrb = File.join(dir, "main.mrb")
      sources = FaRuby::SourceSet.for_program(path)
      assert system(compiler, "-o", mrb, *sources, out: File::NULL, err: File::NULL),
             "mrbc に失敗しました"
      irep = FaRuby::MrbParser.new(File.binread(mrb)).parse.irep
      sim = FaRuby::KvVmSimulator.new
      sim.load_irep_and_run(irep, max_steps: 100_000)
      return sim
    end
  end

  def dm(sim, address) = sim.devices[DEVICE_TYPE_DM].read_s16(address)

  # **クラスも定数もインスタンス変数も境目をまたげます。** 連結と同じなので
  # 当然ではありますが、faRuby の前処理 (`C::LIMIT` の畳み込みなど) が
  # ファイルを分けても同じように効くことをここで押さえます
  def test_分けたファイルのクラスをメインから使える
    sim = run_split(<<~RUBY, "counter.lib.rb" => COUNTER_LIB)
      # library: counter.lib.rb

      c = Counter.new
      c.tick
      c.tick
      $DM100 = c.value
      $DM101 = Counter::LIMIT
    RUBY

    assert_equal 2, dm(sim, 100)
    assert_equal 9, dm(sim, 101)
  end

  # 2 本以上でも同じ。後ろのファイルから前のファイルの定義が見えます
  def test_分けたファイルどうしでも参照できる
    doubler = <<~LIB
      class Doubler
        def twice
          c = Counter.new
          c.tick
          c.value + Counter::LIMIT
        end
      end
    LIB

    main = <<~RUBY
      # library: counter.lib.rb
      # library: double.lib.rb

      $DM102 = Doubler.new.twice
    RUBY

    sim = run_split(main, "counter.lib.rb" => COUNTER_LIB, "double.lib.rb" => doubler)
    assert_equal 10, dm(sim, 102)
  end
end
