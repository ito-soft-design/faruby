# コンベア移載装置 (MELSEC)
# devices: conv_trans.devices.rb
#
# コンベア 1 で流れてきたワークを検知して止め、押出しシリンダで
# コンベア 2 に移します。移載数は D0 に記録されます。
#
# 対象機種は Q / iQ-R。KV には Y0 が無いので、動かすには表を
# 書き換えます。
#
# **simulation は設備が無いときだけです。** 実機では loop から
# 外してください。

@timer1 = nil
@timer_y0 = nil
@timer_y2 = nil
@timer_y3 = nil

@cycle_pre_end = false
@cycle_end = false

@runnig_up = false
@ex_runnig = false


def cycle

  # m0パルス
  @runnig_up = @ex_runnig != @runnig
  @ex_runnig = @runnig


  # 運転中
  if @run_btn && @cyl_ret_sen && !@moving_to_org
    @runnig = true
  end
  if @stop_done || @emg_stop_err
    @runnig = false
  end

  # サイクル停止要求
  if @stop_btn
    @stop_req = true
  end
  if !@runnig || @run_btn
    @stop_req = false
  end

  # サイクル停止完了
  if @stop_req && (@s1 || (@s4 && @cyl_ret_sen))
    @stop_done = true
  else
    @stop_done = false
  end

  # 運転中のシーケンス
  if @runnig

    # S1: コンベア1運転
    if @runnig_up || (@s4 && @cyl_ret_sen)
      @s1 = true
    end
    if @s2
      @s1 = false
    end

    # S2: ワーク検知でコンベア1停止
    if @s1 && @work_sen
      @s2 = true
    end
    if @s3
      @s2 = false
    end

    # S3: 押出し前進
    if @s2 && @work_sen_on_dly
      @s3 = true
    end
    if @s4
      @s3 = false
    end

    # S4: 押出し後退
    if @s3 && @cyl_move_sen
      @s4 = true
    end
    if @s1
      @s4 = false
    end

  else
    @s1 = false
    @s2 = false
    @s3 = false
    @s4 = false
  end

  # 非常停止
  if !@emg_stop_btn
    @emg_stop_err = true
  else
    if @reset_btn
      @emg_stop_err = false
    end
  end

  # 原点復帰
  if @reset_btn && !@runnig
    @moving_to_org = true
  end
  if @cyl_ret_sen || @emg_stop_err
    @moving_to_org = false
  end

  # センサ遅延
  if @work_sen
    @timer1 ||= $FARUBY_TICKS
    if ($FARUBY_TICKS - @timer1) >= 400
      @work_sen_on_dly = true
    end
  else
    @timer1 = nil
    @work_sen_on_dly = false
  end

  # 移載数
  @cycle_end = @s4
  if @cycle_end && (@cycle_end != @cycle_pre_end)
    @transfer_count = @transfer_count + 1
  end
  @cycle_pre_end = @cycle_end

  # コンベアモーター1
  @conv_1_out = @s1
  # コンベアモーター2
  @conv_2_out = @runnig
  # 押出しSOL前進
  @cyl_move_out = @s3 && !@cyl_ret_out
  # 押出しSOL後退
  @cyl_ret_out = (@s4 || @moving_to_org) && !@cyl_move_out
  # 運転表示灯
  @run_lamp = @runnig
  # サイクル停止表示灯
  @stop_lamp = @stop_req && $FARUBY_CLOCK_1S
  # 非常停止表示灯
  @emg_stop_lamp = @emg_stop_err

end

# 設備が無いときにセンサを模擬動作します。**実機では呼びません**
def simulation

  if @conv_1_out
    @timer_y0 ||= $FARUBY_TICKS
    if ($FARUBY_TICKS - @timer_y0) >= 1000
      @work_sen = true
    end
  else
    @timer_y0 = nil
  end

  if @cyl_move_out
    @timer_y2 ||= $FARUBY_TICKS
    if ($FARUBY_TICKS - @timer_y2) >= 500
      @cyl_move_sen = true
    end
    @cyl_ret_sen = false
    @work_sen = false if @cyl_move_sen
  else
    @timer_y2 = nil
  end

  if @cyl_ret_out
    @timer_y3 ||= $FARUBY_TICKS
    if ($FARUBY_TICKS - @timer_y3) >= 500
      @cyl_ret_sen = true
    end
    @cyl_move_sen = false
  else
    @timer_y3 = nil
  end

end

loop do
  cycle
  simulation
end
