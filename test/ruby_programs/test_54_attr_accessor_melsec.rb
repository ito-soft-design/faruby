# attr_accessor / attr_reader / attr_writer
#
# 対象機種: Q, iQ-R
#
# **キーエンス版から機種名だけを置き換えたものです** (`DM` → `D`)。
#
# **読み書きのメソッドはホストが合成します。** `OP_DEF` は出ず、VM にも
# 足していません。メソッド表へは転送のときに書き込みます。
#
# 期待値:
#   $D1290 = 30     attr_accessor で書いて読む
#   $D1291 = 100    attr_reader
#   $D1292 = 70     合成した読み手と自分で書いたメソッドが混ざる
#   $D1293 = 3      1 行に 2 つの名前
#   $D1294 = 30     オブジェクトごとに別の場所
#
# 実機でのみ意味を持つ検証。

class Tank
  attr_accessor :level
  attr_reader :cap

  def initialize
    @level = 0
    @cap = 100
  end

  def room
    @cap - @level
  end
end

t = Tank.new
t.level = 30
$D1290 = t.level
$D1291 = t.cap
$D1292 = t.room

class Pair
  attr_accessor :a, :b
end

p1 = Pair.new
p2 = Pair.new
p1.a = 1
p1.b = 2
p2.a = 10
p2.b = 20
$D1293 = p1.a + p1.b
$D1294 = p2.a + p2.b
