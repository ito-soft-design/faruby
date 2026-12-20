# 型タグの確認
#
# 対象機種: Q, iQ-R
#
# **キーエンス版から機種名だけを置き換えたものです** (`DM` → `D`、`MR` → `M`)。
# アドレスはそのままで、faRuby の D4000-D7999 とも GX Works2 が一時変数に使う
# D8000 以降とも重なりません。
#
# 値だけを見ていたころは nil も false も 0 も同じで、
# if 0 が偽、nil == false が真になっていた。
#
# 期待値:
#   $D500 = 1   0 は真 (Ruby の仕様)
#   $D501 = 1   nil は偽
#   $D502 = 1   false は偽
#   $D503 = 1   nil == false は偽
#   $D504 = 1   false == 0 は偽
#   $D505 = -4  -7 / 2 は切り下げ
#
# **四則演算も型を見ません** (doc/differences.md)。`nil` は値 0 なので
# 0 として計算され、結果は整数になります。Ruby なら NoMethodError です。
#   $D506 = 1   nil + 1 は 1
#   $D507 = 1   1 + nil も 1
#   $D508 = -1  nil - 1 は -1
#   $D509 = -1  nil * 2 は 0 (0 は未初期化と区別が付かないので 1 引く)
#
# 実機でのみ意味を持つ検証。

# 整数の 0 は真
zero = 0
if zero
  $D500 = 1
else
  $D500 = 0
end

# nil は偽
nothing = nil
if nothing
  $D501 = 0
else
  $D501 = 1
end

# false は偽
no = false
if no
  $D502 = 0
else
  $D502 = 1
end

# nil == false は偽
if nothing == no
  $D503 = 0
else
  $D503 = 1
end

# false == 0 は偽
if no == zero
  $D504 = 0
else
  $D504 = 1
end

# 整数除算は切り下げ
a = -7
b = 2
$D505 = a / b

# 四則演算は型を見ない。nil は 0 として計算される
# **意図した機能ではありません。** 止まらないので気づけない差で、
# これが動くために `h[k] += 1` が新しい鍵でも通ります (doc/differences.md)
$D506 = nothing + 1
$D507 = 1 + nothing
$D508 = nothing - 1
$D509 = nothing * 2 - 1
