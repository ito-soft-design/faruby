# オブジェクトごとに別のデバイス
# devices: test_51_object_devices_melsec.devices.rb
#
# 対象機種: Q, iQ-R
#
# **キーエンス版からデバイス名だけを置き換えたものです** (`DM` → `D`, `MR` → `M`)。
#
# **表に幅を付けた名前はハンドルになります** (`map "cyl1_out", "D1250", 1`)。
# 住所ではなく「種別 + 基点」を持つ値なので `@` に持たせられ、インスタンス
# 変数はオブジェクトごとに別なので、**同じクラスから作った 2 台が別の
# デバイスを叩きます**。VM には足すものがありません。
#
# **実機で効くのは添字で 1 ビットを読む形です** (`@lamp[0]`)。書き込みと
# 幅サフィックス付きの読み (`$MRL[64]`) は前から通っていましたが、1 ビットの
# 読みはここが初めての通り道です。
#
# **平らな名前は 1 本のデバイスのままです** (`@shared`)。名前からデバイスを
# 引くのはオブジェクトごとの割り当てより先なので、2 台で共有します。
#
# 期待値:
#   $D1250 = 11       1 台目の出力が入った先 (ハンドル越し)
#   $D1251 = 22       2 台目は別のデバイス
#   $D1254 = 11       オブジェクト越しに読み戻せる
#   $D1255 = 9        2 台目のセンサをメソッドの中から読む
#   $D1256 = 1        1 台目のランプ (添字で 1 ビットを読む)
#   $D1257 = 0        2 台目は点いていない
#   $D1258 = 9        平らな名前は 2 台で共有 (後に書いた方)
#   $D1261 = 9        その共有先のデバイス
#
# 実機でのみ意味を持つ検証。

class Cyl
  def initialize(out, sen, lamp)
    @out = out
    @sen = sen
    @lamp = lamp
  end

  def out = @out[0]
  def sen = @sen[0]
  def lamp? = @lamp[0]

  def out=(v) ; @out[0] = v ; end

  def lamp_on
    @lamp[0] = true
  end

  # 平らな名前。**2 台で同じ 1 本**を指す
  def shared = @shared
  def shared=(v) ; @shared = v ; end
end

$cyl1_sen[0] = 7
$cyl2_sen[0] = 9

a = Cyl.new($cyl1_out, $cyl1_sen, $lamp1)
b = Cyl.new($cyl2_out, $cyl2_sen, $lamp2)

a.out = 11
b.out = 22
a.lamp_on

a.shared = 3
b.shared = 9

$D1254 = a.out
$D1255 = b.sen
$D1256 = a.lamp? ? 1 : 0
$D1257 = b.lamp? ? 1 : 0
$D1258 = a.shared
