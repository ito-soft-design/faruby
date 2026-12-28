# コンベア移載装置の割り付け表 (MELSEC)
#
# 名前は、プログラム側で `$run_btn` または `@run_btn` と書けば実デバイスにアクセスできます。

FaRuby.devices do
  # --- 入力 ---
  map "run_btn",          "M1000"
  map "stop_btn",         "M1001"
  map "emg_stop_btn",     "M1002"   # b 接点。押されていないとき ON
  map "work_sen",         "M1003"
  ref "cyl_mov_sen_ref",  "M1004"   # 参照
  ref "cyl_ret_sen_ref",  "M1005"   # 参照
  map "reset_btn",        "M1006"

  # --- 出力 ---
  map "conv_1_out",       "Y0"
  map "conv_2_out",       "Y1"
  ref "cyl_mov_out_ref",  "Y2"      # 参照
  ref "cyl_ret_out_ref",  "Y3"      # 参照
  map "run_lamp",         "Y4"
  map "stop_lamp",        "Y5"
  map "emg_stop_lamp",    "Y6"

  # --- 状態 ---
  map "running",        "M0"
  map "stop_req",       "M1"
  map "stop_done",      "M2"
  map "s1",             "M11"
  map "s2",             "M12"
  map "s3",             "M13"
  map "s4",             "M14"
  map "moving_to_org",  "M20"
  map "emg_stop_err",   "M30"
  map "work_sen_on_dly", "M40"
  map "transfer_count", "D0"
end
