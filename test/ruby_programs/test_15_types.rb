# 型タグの確認
#
# 対象機種: KV-5000, KV-X500
#
# 値だけを見ていたころは nil も false も 0 も同じで、
# if 0 が偽、nil == false が真になっていた。
#
# 期待値:
#   $DM500 = 1   0 は真 (Ruby の仕様)
#   $DM501 = 1   nil は偽
#   $DM502 = 1   false は偽
#   $DM503 = 1   nil == false は偽
#   $DM504 = 1   false == 0 は偽
#   $DM505 = -4  -7 / 2 は切り下げ
#
# **四則演算も型を見ません** (doc/differences.md)。`nil` は値 0 なので
# 0 として計算され、結果は整数になります。Ruby なら NoMethodError です。
#   $DM506 = 1   nil + 1 は 1
#   $DM507 = 1   1 + nil も 1
#   $DM508 = -1  nil - 1 は -1
#   $DM509 = -1  nil * 2 は 0 (0 は未初期化と区別が付かないので 1 引く)
#
# 実機でのみ意味を持つ検証。

# 整数の 0 は真
zero = 0
if zero
  $DM500 = 1
else
  $DM500 = 0
end

# nil は偽
nothing = nil
if nothing
  $DM501 = 0
else
  $DM501 = 1
end

# false は偽
no = false
if no
  $DM502 = 0
else
  $DM502 = 1
end

# nil == false は偽
if nothing == no
  $DM503 = 0
else
  $DM503 = 1
end

# false == 0 は偽
if no == zero
  $DM504 = 0
else
  $DM504 = 1
end

# 整数除算は切り下げ
a = -7
b = 2
$DM505 = a / b

# 四則演算は型を見ない。nil は 0 として計算される
# **意図した機能ではありません。** 止まらないので気づけない差で、
# これが動くために `h[k] += 1` が新しい鍵でも通ります (doc/differences.md)
$DM506 = nothing + 1
$DM507 = 1 + nothing
$DM508 = nothing - 1
$DM509 = nothing * 2 - 1
