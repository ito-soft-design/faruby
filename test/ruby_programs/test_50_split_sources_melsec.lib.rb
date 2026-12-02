# 分けたファイル (test_50_split_sources_melsec.rb が `# library:` 行で指します)
#
# **これはプログラムではありません。** 単体では期待値を持たないので、
# `rake hw` の一覧からは名前 (`.lib.rb`) で外しています
# (tools/hardware_check.rb の `NOT_PROGRAMS`)。`.devices.rb` と同じ扱いです。
#
# **`# library:` 行はメインにだけ書きます。** ここにもう 1 本書くと
# コンパイル時に止まります (入れ子は辿りません)。

SITE = 3

class Tank
  LIMIT = 40

  def initialize
    @level = 0
  end

  def fill(n)
    @level = @level + n
  end

  def level
    @level
  end

  # **クラスの中から素の名前で読んでいます。** ホスト側で `Tank::LIMIT` に
  # 畳まれるので、ファイルを分けても外からの `Tank::LIMIT` と同じ枠です
  def full?
    @level >= LIMIT
  end
end
