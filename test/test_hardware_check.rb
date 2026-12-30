# frozen_string_literal: true

require "minitest/autorun"

require_relative "../tools/hardware_check"

# 実機確認の見出しの読み取り
#
# **プログラムの見出しがそのまま期待値です。** 別に表を持つと、片方だけ
# 直して気づかない形になります。ここで見るのは読み取りだけで、実行には
# PLC が要ります (`rake hw`)。
class TestHardwareCheck < Minitest::Test
  Check = FaRuby::HardwareCheck

  # === 期待値 ===

  def test_expectations_are_read_from_the_heading
    source = <<~RUBY
      # 見出し
      #
      # 期待値:
      #   $DM120 = 1       説明
      #   $DM121 = -2
      #
      # 実機でのみ意味を持つ検証。

      $DM120 = 1
    RUBY

    assert_equal [["DM120", 1], ["DM121", -2]], Check.expectations(source)
  end

  # 幅サフィックス付きと実数
  def test_expectations_keep_the_width_suffix_and_read_floats
    source = "# 期待値:\n#   $DM520F = 3.0\n#   $DM526 = 3\n"

    assert_equal [["DM520F", 3.0], ["DM526", 3]], Check.expectations(source)
  end

  # 見出しが終わったら止める。本文の代入を期待値と間違えないこと
  def test_expectations_stop_at_the_end_of_the_heading
    source = "# 期待値:\n#   $DM120 = 1\n\n$DM121 = 2\n"

    assert_equal [["DM120", 1]], Check.expectations(source)
  end

  def test_a_program_without_a_heading_has_no_expectations
    assert_empty Check.expectations("a = 1\nb = 2\n")
  end

  # === 対象機種 ===

  # **タイマ・カウンタは KV-X500 で使えません。** 機種を書いておけば飛ばせる
  def test_the_models_line_limits_the_program
    source = "# 対象機種: KV-5000\n#\n# 期待値:\n#   $DM126 = 0\n"

    assert_equal ["KV-5000"], Check.models(source)
  end

  def test_several_models_can_be_listed
    assert_equal %w[KV-5000 KV-X500], Check.models("# 対象機種: KV-5000, KV-X500\n")
  end

  # 書かなければどの機種でも走らせる
  def test_without_the_line_the_program_runs_anywhere
    assert_nil Check.models("# 見出し\n# 期待値:\n#   $DM120 = 1\n")
  end

  # === プログラム ===

  # 見出しの機種名が書き間違いだと黙って飛ばされ続ける
  def test_every_models_line_names_a_model_we_have
    bad = Dir[File.join(Check::PROGRAM_DIR, "*.rb")].filter_map do |path|
      models = Check.models(File.read(path, encoding: "utf-8"))
      next unless models

      unknown = models - FaRuby::Dialect.models
      "#{File.basename(path)}: #{unknown.join(', ')}" unless unknown.empty?
    end

    assert_empty bad
  end

  # 期待値を拾えない書き方を見つける
  #
  # **見出しが `期待値:` でないと 1 つも拾いません。** 書いたつもりで「0 値」の
  # まま通ってしまい、気づけません (`test_25_strings` の 15 値が長いあいだ検査
  # されていませんでした)。値を 1 行 1 つで書くことも併せて要ります。
  #
  # **検査しないプログラムは目印を書きます。** レジスタやローカル変数を見る
  # もの (`test_10` / `test_11`) と、終わらないもの (`test_39`) です。
  NO_CHECK_MARK = "rake hw では値を検査しません"

  def test_every_program_has_expectations_or_says_it_has_none
    bad = hardware_programs.reject do |path|
      source = File.read(path, encoding: "utf-8")
      Check.expectations(source).any? || source.include?(NO_CHECK_MARK)
    end

    assert_empty bad.map { |p| File.basename(p) },
                 "期待値が 0 値です。見出しを `# 期待値:` にして 1 行 1 値で " \
                 "書くか、検査しないなら「#{NO_CHECK_MARK}」と書いてください"
  end

  # === 割り付け表 ===

  # `# devices:` 行の書き間違いと、表の中の誤りをここで見つける
  #
  # **割り付け先が実デバイスとして読めるかは機種で違います** (三菱には X / Y が
  # ある)。プログラムが名乗った機種すべてで読めることを確かめます。実機に
  # 繋がなくても分かるので、転送する前に止まります。
  def test_every_devices_line_points_at_a_readable_table
    bad = hardware_programs.filter_map do |path|
      map = FaRuby::DeviceMap.for_program(path)
      next if map.empty?

      models = Check.models(File.read(path, encoding: "utf-8")) || FaRuby::Dialect.models
      models.each do |model|
        FaRuby::DeviceSyntax.for_dialect(FaRuby::Dialect.for(model), mapping: map.mapping)
      end
      nil
    rescue FaRuby::CodegenError => e
      "#{File.basename(path)}: #{e.message}"
    end

    assert_empty bad
  end

  # 表そのものは PLC に送るものではないので、プログラムとして数えない
  def test_a_table_is_not_a_program
    assert_includes hardware_programs.map { |p| File.basename(p) }, "test_40_device_map.rb"
    refute_includes hardware_programs.map { |p| File.basename(p) },
                    "test_40_device_map.devices.rb"
  end

  # === 分けたファイル ===

  # **`# library:` 行で呼ばれる側は単体では期待値を持ちません。**
  # 一覧に出すと「期待値なし」で飛ばされ続け、走らせた本数も狂います
  def test_a_library_is_not_a_program
    names = hardware_programs.map { |p| File.basename(p) }
    assert_includes names, "test_50_split_sources.rb"
    refute_includes names, "test_50_split_sources.lib.rb"
  end

  # 分けたファイルは、メインから実際に引けること
  def test_every_library_line_points_at_a_file
    bad = hardware_programs.filter_map do |path|
      FaRuby::SourceSet.for_program(path)
      nil
    rescue FaRuby::CodegenError => e
      "#{File.basename(path)}: #{e.message}"
    end

    assert_empty bad
  end

  private

  # **一覧の作り方は 1 箇所です** (`Check::NOT_PROGRAMS`)。写すと片方だけ
  # 直して気づかない形になります
  def hardware_programs
    Dir[File.join(Check::PROGRAM_DIR, "*.rb")]
      .reject { |p| Check::NOT_PROGRAMS.any? { |suffix| p.end_with?(suffix) } }
  end
end
