# クラスメソッド (`def self.` と `class << self`)
#
# 対象機種: KV-5000, KV-X500
#
# **クラスメソッドは特異クラスの行に入ります。** `OP_SCLASS` が
# クラス表を引いて定義先を切り替え、`Counter.limit` も同じ行を引きます。
# クラスメソッドの中では self がクラスなので、`limit` をレシーバ無しで
# 呼べます。
#
# 期待値:
#   $DM1280 = 5      def self.limit
#   $DM1281 = 10     クラスメソッドから self のクラスメソッド
#   $DM1282 = 15     引数つき
#   $DM1283 = 4      インスタンスメソッドから Counter.limit
#   $DM1284 = 3      class << self
#   $DM1285 = 7      トップレベルの def self. (main の行)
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

$DM1280 = Counter.limit
$DM1281 = Counter.twice
$DM1282 = Counter.add(10)
$DM1283 = Counter.new.room
$DM1284 = Tank.level
$DM1285 = base
