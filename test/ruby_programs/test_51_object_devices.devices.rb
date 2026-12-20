# test_51_object_devices.rb の割り付け表
#
# **`ref` の 6 本がハンドルです。** 1 台ぶんずつ別のデバイスを指します。
# `shared` だけ幅を付けていないので、今までどおり 1 本のデバイスです。

FaRuby.devices do
  # シリンダ 1 台ぶん。ref は渡せるデバイス
  ref "cyl1_out", "DM1250"
  ref "cyl2_out", "DM1251"
  ref "cyl1_sen", "DM1252"
  ref "cyl2_sen", "DM1253"

  # ビットデバイスのハンドル
  ref "lamp1", "MR300"
  ref "lamp2", "MR301"

  # map は中身。インスタンスをまたいで共有される
  map "shared", "DM1261"
end
