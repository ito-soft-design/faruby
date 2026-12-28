# クラスメソッド (`def self.` と `class << self`)
#
# 対象機種: Q, iQ-R
#
# **キーエンス版から機種名だけを置き換えたものです** (`DM` → `D`)。
#
# **クラスメソッドは特異クラスの行に入ります。** `OP_SCLASS` が
# クラス表を引いて定義先を切り替え、`Counter.limit` も同じ行を引きます。
# クラスメソッドの中では self がクラスなので、`limit` をレシーバ無しで
# 呼べます。
#
# 期待値:
#   $D1280 = 5      def self.limit
#   $D1281 = 10     クラスメソッドから self のクラスメソッド
#   $D1282 = 15     引数つき
#   $D1283 = 4      インスタンスメソッドから Counter.limit
#   $D1284 = 3      class << self
#   $D1285 = 7      トップレベルの def self. (main の行)
#
# 実機でのみ意味を持つ検証。

class Counter
  def self.limit
    5
  end

  def self.twice
    limit + limit
  end

  def self.add(n)
    n + limit
  end

  def room
    Counter.limit - 1
  end
end

class Tank
  class << self
    def level
      3
    end
  end
end

def self.base
  7
end

$D1280 = Counter.limit
$D1281 = Counter.twice
$D1282 = Counter.add(10)
$D1283 = Counter.new.room
$D1284 = Tank.level
$D1285 = base
