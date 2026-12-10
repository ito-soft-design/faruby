# コンベア移載装置 (MELSEC)
# devices: conv_trans.devices.rb
#
# コンベア 1 で流れてきたワークを検知して止め、押出しシリンダで
# コンベア 2 に移します。移載数は D0 に記録されます。
#
# 対象機種は Q / iQ-R
#
# **simulation は入力を模擬的に変化させます。
# ** 実機では loop から外してください。

@timer1 = nil
@timer_y0 = nil
@timer_y2 = nil
@timer_y3 = nil

@cycle_pre_end = false
@cycle_end = false

@running_up = false
@ex_running = false

class Cylinder
  # **デバイスのハンドルを受け取ります。** 表の `ref` はデバイスの参照になります。
  def initialize(mov_out_ref, ret_out_ref, mov_sen_ref, ret_sen_ref)
    @mov_out_ref = mov_out_ref
    @ret_out_ref = ret_out_ref
    @mov_sen_ref = mov_sen_ref
    @ret_sen_ref = ret_sen_ref

    # **確定するまでの時間** (センサのチャタリング防止)
    @settle_ms = 300
    # **指令してからこの時間で到達しなければ異常**
    @timeout_ms = 3000

    @mov_dly = nil
    @ret_dly = nil
    @mov_at = nil
    @ret_at = nil
  end


  # 前進指令。
  def do_move
    @ret_at = nil
    if moved?
      @mov_at = nil
    else
      @ret_out_ref[0] = false
      @mov_out_ref[0] = true
      @mov_at ||= $FARUBY_TICKS
    end
  end

  # 後退指令
  def do_return
    @mov_at = nil
    if returned?
      @ret_at = nil
    else
      @mov_out_ref[0] = false
      @ret_out_ref[0] = true
      @ret_at ||= $FARUBY_TICKS
    end
  end

  # 停止指令
  def do_stop
    @mov_out_ref[0] = false
    @ret_out_ref[0] = false
    @mov_at = nil
    @ret_at = nil
  end

  # **端に到達した時や異常の時に停止させます。** 毎周期呼んで確認します
  def update
    @mov_out_ref[0] = false if moved? || move_error?
    @ret_out_ref[0] = false if returned? || return_error?
  end

  # **前進させているのに前進端に着かない。** 引っかかり・配管抜け・センサ不良
  def move_error?
    if @mov_at
      ($FARUBY_TICKS - @mov_at) >= @timeout_ms
    else
      false
    end
  end

  # 後退させているのに後退端に着かない
  def return_error?
    if @ret_at
      ($FARUBY_TICKS - @ret_at) >= @timeout_ms
    else
      false
    end
  end

  def error? = move_error? || return_error?

  # 前進端に着いて整定したか (@settle_ms)
  def moved?
    if @mov_sen_ref[0] && !@ret_sen_ref[0]
      @mov_dly ||= $FARUBY_TICKS
      ($FARUBY_TICKS - @mov_dly) >= @settle_ms
    else
      @mov_dly = nil
      false
    end
  end

  # 後退端に着いて整定したか (@settle_ms)
  def returned?
    if @ret_sen_ref[0] && !@mov_sen_ref[0]
      @ret_dly ||= $FARUBY_TICKS
      ($FARUBY_TICKS - @ret_dly) >= @settle_ms
    else
      @ret_dly = nil
      false
    end
  end
end

@cyl = Cylinder.new($cyl_mov_out_ref, $cyl_ret_out_ref,
                    $cyl_mov_sen_ref, $cyl_ret_sen_ref)

def cycle

  # m0パルス
  @running_up = @ex_running != @running
  @ex_running = @running


  # 運転中
  if @run_btn && @cyl.returned? && !@moving_to_org
    @running = true
  end
  if @stop_done || @emg_stop_err
    @running = false
  end

  # サイクル停止要求
  if @stop_btn
    @stop_req = true
  end
  if !@running || @run_btn
    @stop_req = false
  end

  # サイクル停止完了
  if @stop_req && (@s1 || (@s4 && @cyl.returned?))
    @stop_done = true
  else
    @stop_done = false
  end

  # 運転中のシーケンス
  if @running

    # S1: コンベア1運転
    if @running_up || (@s4 && @cyl.returned?)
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
    if @s3 && @cyl.moved?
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
  if @reset_btn && !@running
    @moving_to_org = true
  end
  if @cyl.returned? || @emg_stop_err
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
  @conv_2_out = @running
  # 押出しSOL。**指令はシリンダに頼みます** (両励磁の防止は中)
  if @s3
    @cyl.do_move
  elsif @s4 || @moving_to_org
    @cyl.do_return
  else
    @cyl.do_stop
  end
  # 運転表示灯
  @run_lamp = @running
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

  if $cyl_mov_out_ref[0]
    @timer_y2 ||= $FARUBY_TICKS
    if ($FARUBY_TICKS - @timer_y2) >= 500
      $cyl_mov_sen_ref[0] = true
    end
    $cyl_ret_sen_ref[0] = false
    @work_sen = false if $cyl_mov_sen_ref[0]
  else
    @timer_y2 = nil
  end

  if $cyl_ret_out_ref[0]
    @timer_y3 ||= $FARUBY_TICKS
    if ($FARUBY_TICKS - @timer_y3) >= 500
      $cyl_ret_sen_ref[0] = true
    end
    $cyl_mov_sen_ref[0] = false
  else
    @timer_y3 = nil
  end

end

loop do
  cycle
  @cyl.update      # 着いたシリンダの指令を落とす
  simulation
end
