# frozen_string_literal: true

require "minitest/autorun"
require "tempfile"

require_relative "../simulator/kv_vm_simulator"
require_relative "temp_dir"

# mrbc を使った end-to-end テスト
# mrbc がインストールされていない場合はスキップされます
class TestEndToEnd < Minitest::Test

# テストは既定レイアウト (faruby_default.yml) を使う。
# 利用者の faruby.yml に影響されないようにするため。
def layout
  FaRuby::MemoryLayout.default
end
  MRBC_PATHS = [
    "C:/mruby-build/mruby/build/host/bin/mrbc.exe",
    File.expand_path("../../mruby/build/host/bin/mrbc.exe", __dir__),
    File.expand_path("../../mruby/build/host/bin/mrbc", __dir__),
  ].freeze

  def setup
    @mrbc = find_mrbc
    skip "mrbc not found" unless @mrbc
  end

  def test_01_literal
    result = compile_and_run("a = 3\n")
    assert_equal 3, result[:locals]["a"]
  end

  def test_02_add
    result = compile_and_run("a = 1\nb = 2\nc = a + b\n")
    assert_equal 1, result[:locals]["a"]
    assert_equal 2, result[:locals]["b"]
    assert_equal 3, result[:locals]["c"]
  end

  def test_03_arith
    result = compile_and_run("a = 1 + 2\nb = a * 3\n")
    assert_equal 3, result[:locals]["a"]
    assert_equal 9, result[:locals]["b"]
  end

  def test_04_all_ops
    result = compile_and_run("x = 100\ny = x - 37\nz = y / 3\n")
    assert_equal 100, result[:locals]["x"]
    assert_equal 63,  result[:locals]["y"]
    assert_equal 21,  result[:locals]["z"]
  end

  def test_negative_number
    result = compile_and_run("a = -5\nb = a + 10\n")
    assert_equal(-5, result[:locals]["a"])
    assert_equal 5,  result[:locals]["b"]
  end

  def test_larger_number
    result = compile_and_run("a = 1000\nb = a * 2\n")
    assert_equal 1000, result[:locals]["a"]
    assert_equal 2000, result[:locals]["b"]
  end

  # OP_LOADI のオペランドは符号なし (0-255)。負値は OP_LOADINEG が受け持つ。
  # 符号付きとして扱っていたころは 128 以上が負になり、`while i < 200` が
  # 一度も回らなかった。境界をまたぐ値を実際にコンパイルして確認する。
  def test_literals_across_the_signed_byte_boundary
    [127, 128, 200, 255, 256].each do |n|
      result = compile_and_run("a = #{n}\n")
      assert_equal n, result[:locals]["a"], "リテラル #{n}"
    end
  end

  def test_negative_literals_across_the_byte_boundary
    [-1, -127, -128, -200, -255, -256].each do |n|
      result = compile_and_run("a = #{n}\n")
      assert_equal n, result[:locals]["a"], "リテラル #{n}"
    end
  end

  # ループの上限が 127 を超えても回ること
  def test_loop_bound_above_the_signed_byte_boundary
    source = <<~RUBY
      i = 0
      while i < 200
        i = i + 1
      end
    RUBY
    result = compile_and_run(source)
    assert_equal 200, result[:locals]["i"]
  end

  def test_if_true_branch
    source = <<~RUBY
      a = 5
      b = 0
      if a > 3
        b = 1
      else
        b = 2
      end
    RUBY
    result = compile_and_run(source)
    assert_equal 5, result[:locals]["a"]
    assert_equal 1, result[:locals]["b"]
  end

  def test_if_false_branch
    source = <<~RUBY
      a = 1
      b = 0
      if a > 3
        b = 1
      else
        b = 2
      end
    RUBY
    result = compile_and_run(source)
    assert_equal 1, result[:locals]["a"]
    assert_equal 2, result[:locals]["b"]
  end

  def test_while_loop
    source = <<~RUBY
      a = 0
      i = 0
      while i < 5
        a = a + i
        i = i + 1
      end
    RUBY
    result = compile_and_run(source)
    assert_equal 10, result[:locals]["a"]  # 0+1+2+3+4 = 10
    assert_equal 5, result[:locals]["i"]
  end

  # --- マイルストーン3: グローバル変数テスト ---

  def test_global_var_write
    source = <<~RUBY
      $foo = 42
    RUBY
    result = compile_and_run(source)
    assert_equal 42, result[:sim].global_value("$foo")
  end

  def test_global_var_read_write
    source = <<~RUBY
      $foo = 10
      a = $foo + 5
    RUBY
    result = compile_and_run(source)
    assert_equal 10, result[:sim].global_value("$foo")
    assert_equal 15, result[:locals]["a"]
  end

  def test_global_var_in_loop
    source = <<~RUBY
      $count = 0
      i = 0
      while i < 5
        $count = $count + 1
        i = i + 1
      end
    RUBY
    result = compile_and_run(source)
    assert_equal 5, result[:sim].global_value("$count")
    assert_equal 5, result[:locals]["i"]
  end

  def test_global_var_dm_device
    source = <<~RUBY
      $DM100 = 42
    RUBY
    result = compile_and_run(source)
    # DM100 はデバイスタイプ1 (DM), アドレス100 にマッピングされる
    sim = result[:sim]
    assert_equal 42, sim.global_value("$DM100")
    # DM デバイスメモリ (devices[1]) のアドレス100に書き込まれていることを確認
    assert_equal 42, sim.devices[1].read_s16(100)
  end

  # --- 実デバイスアクセステスト ---

  def test_device_io_multi_device
    source = <<~RUBY
      $DM100 = 42
      $MR10 = 1
      $MR200 = $DM100 + $MR10
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]
    # DM デバイス (type=1, ワード): 既定は16ビット符号付き
    assert_equal 42, sim.devices[1].read_s16(100)
    # MR デバイス (type=4, ビット): 0 or 1
    assert_equal 1, sim.devices[4].read_u16(10)
    # MR デバイス (type=4, ビット): 42+1=43 → 非0 → 1
    # MR200 は HEXDEC → Z offset = 32
    assert_equal 1, sim.devices[4].read_u16(32)
  end

  def test_device_io_zf
    source = <<~RUBY
      $ZF500 = 999
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]
    assert_equal 999, sim.global_value("$ZF500")
    assert_equal 999, sim.devices[2].read_s16(500)
  end

  def test_device_io_loop_dm
    source = <<~RUBY
      $DM0 = 0
      i = 0
      while i < 10
        $DM0 = $DM0 + i
        i = i + 1
      end
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]
    # 0+1+2+...+9 = 45
    assert_equal 45, sim.devices[1].read_s16(0)
  end

  def test_device_io_cross_device_copy
    source = <<~RUBY
      $DM50 = 123
      $ZF10 = $DM50
      $MR0 = $ZF10
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]
    assert_equal 123, sim.devices[1].read_s16(50)   # DM50 (ワード)
    assert_equal 123, sim.devices[2].read_s16(10)   # ZF10 (ワード)
    assert_equal 1, sim.devices[4].read_u16(0)      # MR0 (ビット): 123→非0→1
  end

  def test_device_io_negative_value
    source = <<~RUBY
      $DM200 = -100
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]
    assert_equal(-100, sim.devices[1].read_s16(200))
  end

  # --- アクセス幅サフィックス ---

  # 既定 (サフィックス無し) は 1 ワードしか占有しない
  def test_device_default_width_is_one_word
    source = <<~RUBY
      $DM400 = 1
      $DM401 = 2
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]

    # 隣接アドレスが独立して使える (32ビット既定なら衝突していた)
    assert_equal 1, sim.devices[1].read_s16(400)
    assert_equal 2, sim.devices[1].read_s16(401)
    assert_equal 1, sim.global_value("$DM400")
    assert_equal 2, sim.global_value("$DM401")
  end

  # L サフィックス: 32ビット符号付き (2ワード)
  def test_device_suffix_long
    source = <<~RUBY
      $DM410L = 100000
      $DM420L = -100000
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]

    assert_equal 100000, sim.global_value("$DM410L")
    assert_equal(-100000, sim.global_value("$DM420L"))
    assert_equal 100000, sim.devices[1].read_s32(410)
    assert_equal(-100000, sim.devices[1].read_s32(420))
  end

  # U サフィックス: 16ビット符号なし
  def test_device_suffix_unsigned
    source = <<~RUBY
      $DM430U = 60000
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]

    assert_equal 60000, sim.global_value("$DM430U")
    assert_equal 60000, sim.devices[1].read_u16(430)
    # 同じビット列を符号付きで読むと負になる
    assert_equal(-5536, sim.devices[1].read_s16(430))
  end

  # D サフィックス: 32ビット符号なし
  def test_device_suffix_unsigned_long
    source = <<~RUBY
      $DM440D = 100000
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]

    assert_equal 100000, sim.global_value("$DM440D")
    assert_equal 100000, sim.devices[1].read_u32(440)
  end

  # 幅の違う変数が同じデバイスを別々に見られる
  def test_device_suffix_mixed_widths
    source = <<~RUBY
      $DM450L = 100000
      $lo = $DM450
      $hi = $DM451
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]

    # 100000 = 0x000186A0 → 下位 0x86A0, 上位 0x0001
    assert_equal 100000, sim.global_value("$DM450L")
    assert_equal 0x0001, sim.global_value("$hi")
    assert_equal(-31072, sim.global_value("$lo"))  # 0x86A0 (34464) を符号付き16ビットで読んだ値
  end

  # F サフィックスは実数として扱われる。整数を代入すると実数に変換される
  def test_device_suffix_float_is_mapped
    rb_file = Tempfile.new(["test", ".rb"], FaRuby::TempDir.path)
    rb_file.write("$DM460F = 1.5\n")
    rb_file.close
    mrb_path = rb_file.path.sub(/\.rb$/, ".mrb")

    begin
      assert system(@mrbc, "-o", mrb_path, rb_file.path)
      irep = FaRuby::MrbParser.new(File.binread(mrb_path)).parse.irep
      codegen = FaRuby::PlcCodegen.new(irep)

      assert_equal FaRuby::VmConstants::ACCESS_F, codegen.device_mappings[0][:access_type]
      # 実数リテラルは IEEE754 単精度でプールに載る
      image = codegen.fixed_image
      layout = codegen.layout
      bits = image[layout.pool_addr(0)] | (image[layout.pool_addr(0) + 1] << 16)
      assert_equal FaRuby::VmConstants::TT_FLOAT, image[layout.pool_type_addr(0)]
      assert_in_delta 1.5, [bits].pack("V").unpack1("e"), 1e-6
    ensure
      rb_file.unlink
      File.delete(mrb_path) if File.exist?(mrb_path)
    end
  end

  # 汎用グローバル変数は 4 ワードのスロットに順番に割り当てられ、
  # デバイステーブルにはスロット先頭のアドレスが入る
  def test_general_global_slot_layout
    source = <<~RUBY
      $foo = 11
      $bar = 22
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]

    assert_equal 11, sim.global_value("$foo")
    assert_equal 22, sim.global_value("$bar")

    # スロット 0 と 1 に重なりなく格納されている (シンボル順は問わない)
    slot_values = [
      sim.em.read_s32(layout.general_global_addr(0)),
      sim.em.read_s32(layout.general_global_addr(1)),
    ]
    assert_equal [11, 22], slot_values.sort

    # 型タグも書かれる。整数を入れたので TT_INTEGER
    assert_equal FaRuby::VmConstants::TT_INTEGER,
                 sim.em.read_u16(layout.general_global_slot_addr(0))
    assert_equal FaRuby::VmConstants::TT_INTEGER,
                 sim.em.read_u16(layout.general_global_slot_addr(1))
  end

  # デバイス名付きグローバルが混在しても汎用グローバルの採番は詰めて行われる
  def test_general_global_numbering_skips_device_symbols
    source = <<~RUBY
      $DM100 = 1
      $foo = 99
    RUBY
    result = compile_and_run(source)
    sim = result[:sim]

    assert_equal 99, sim.global_value("$foo")
    # $DM100 は汎用領域を消費しないので $foo はスロット 0
    assert_equal 99, sim.em.read_s32(layout.general_global_addr(0))
  end

  # === 汎用グローバル変数はどの型でも持てる ===
  #
  # 値スロットをそのまま持つので、型タグごと写る。デバイスと違って幅が無い

  def test_a_general_global_keeps_a_float
    sim = compile_and_run(<<~RUBY)[:sim]
      $g = 2.5
      $DM0 = 0
      if $g == 2.5
        $DM0 = 1
      end
    RUBY

    assert_equal 1, sim.devices[1].read_u16(0), "実数が切り捨てられている"
  end

  # 以前は 0 が入り、整数 0 は Ruby では真なので条件が通っていた
  def test_a_general_global_keeps_false_falsy
    sim = compile_and_run(<<~RUBY)[:sim]
      $g = false
      $DM0 = 0
      if $g
        $DM0 = 1
      end
    RUBY

    assert_equal 0, sim.devices[1].read_u16(0), "false が真になっている"
  end

  def test_a_general_global_keeps_nil_falsy
    sim = compile_and_run(<<~RUBY)[:sim]
      $g = nil
      $DM0 = 0
      if $g
        $DM0 = 1
      end
    RUBY

    assert_equal 0, sim.devices[1].read_u16(0), "nil が真になっている"
  end

  def test_a_general_global_keeps_an_array
    sim = compile_and_run(<<~RUBY)[:sim]
      $g = [1, 2, 3]
      $DM0 = $g.length
    RUBY

    assert_equal 3, sim.devices[1].read_u16(0)
  end

  def test_a_general_global_keeps_a_hash
    sim = compile_and_run(<<~RUBY)[:sim]
      $g = { 1 => 2 }
      $DM0 = $g[1]
    RUBY

    assert_equal 2, sim.devices[1].read_u16(0)
  end

  def test_a_general_global_keeps_a_string
    sim = compile_and_run(<<~RUBY)[:sim]
      $g = "abc"
      $DM100 = $g
    RUBY

    dm = sim.devices[1]

    assert_equal [0x6162, 0x6300], [dm.read_u16(100), dm.read_u16(101)]
  end

  # 入るのはスロット番号だけ。プールは増えない
  def test_a_general_global_does_not_take_a_pool_slot
    sim = compile_and_run(<<~RUBY)[:sim]
      a = [1, 2]
      $g = a
      $DM0 = $g.length
    RUBY

    assert_equal 2, sim.devices[1].read_u16(0)
    assert_equal 1, sim.em.read_u16(layout.array_sp_addr), "配列 1 つぶんだけ使う"
  end

  # === 時間 ===
  #
  # **進める側はここでは見ません。** 経過時間もクロックパルスも、生成した
  # スクリプトがスキャンごとに書き込むものです。シミュレータには 1 スキャンに
  # あたるものが無いので、書き込まれた後の状態を置いて読み出しだけを確かめます。
  # 進める側 (パルスの立ち上がりを数える) は test_kvs_generator が見ます。

  def test_ticks_reads_the_elapsed_milliseconds
    result = compile_and_run("t = $FARUBY_TICKS\n") do |sim|
      sim.em.write_u32(layout.ticks_addr, 123_456)
    end

    assert_equal 123_456, result[:locals]["t"]
  end

  # 32 ビット符号付きで読む。**一周した後も引き算が経過ミリ秒になる**
  def test_ticks_wraps_around_as_a_signed_32bit_value
    # 0x7FFFFFFF (上限) の 2 ミリ秒後。一周して負になっている
    result = compile_and_run("t = $FARUBY_TICKS\nd = t - 2147483647\n") do |sim|
      sim.em.write_u32(layout.ticks_addr, 0x8000_0001)
    end

    assert_equal(-2_147_483_647, result[:locals]["t"], "一周すると負になる")
    assert_equal 2, result[:locals]["d"], "差は一周しても正しい"
  end

  # 汎用グローバルの枠は使わない。**VM 状態の中にある**
  def test_ticks_does_not_take_a_general_global_slot
    result = compile_and_run("$foo = 7\nt = $FARUBY_TICKS\n")
    sim = result[:sim]

    assert_equal 7, sim.em.read_s32(layout.general_global_addr(0)),
                 "$foo がスロット 0 のまま"
  end

  # === クロックパルス ===
  #
  # **真偽値で返ります。** 1 / 0 の整数だと Ruby では 0 も真になり、
  # `if $FARUBY_CLOCK_1S` が常に成り立ってしまいます。

  def test_the_clock_globals_are_true_or_false
    source = <<~RUBY
      $DM0 = 0
      $DM1 = 0
      $DM0 = 1 if $FARUBY_CLOCK_1S
      $DM1 = 1 if $FARUBY_CLOCK_100MS
    RUBY
    sim = compile_and_run(source) do |s|
      write_clock(s, 1000, true)
      write_clock(s, 100, false)
    end[:sim]

    assert_equal 1, sim.devices[1].read_s16(0), "立っているパルスは真"
    assert_equal 0, sim.devices[1].read_s16(1), "落ちているパルスは偽"
  end

  # 型タグごと写るので、真偽値のまま他へ渡せる
  def test_a_clock_keeps_its_type_when_copied
    sim = compile_and_run("$g = $FARUBY_CLOCK_1S\n") { |s| write_clock(s, 1000, true) }[:sim]

    assert_equal FaRuby::VmConstants::TT_TRUE,
                 sim.em.read_u16(layout.general_global_slot_addr(0))
  end

  # 点滅はデバイスへ写すだけで足りる
  def test_a_clock_can_be_copied_to_a_bit_device
    sim = compile_and_run("$MR100 = $FARUBY_CLOCK_1S\n") { |s| write_clock(s, 1000, true) }[:sim]

    assert_equal 1, sim.global_value("$MR100")
  end

  # === 同じ変数に違う型を入れ直す ===
  #
  # スロットごと上書きするので前の値は残らない。**ハッシュとデバイス参照は
  # 値ワードを 2 つ使う**ため、そこから整数へ戻すときに上のワードが
  # 消えることを確かめておく

  def test_a_general_global_can_change_type
    sim = compile_and_run(<<~RUBY)[:sim]
      $g = 2.5
      $g = "abc"
      $g = 7
      $DM0 = $g
    RUBY

    assert_equal 7, sim.devices[1].read_u16(0)
  end

  # ハッシュは +1 に鍵、+2 に値の配列を置く。整数は 32 ビットで書くので両方消える
  def test_a_general_global_leaves_no_upper_word_behind
    sim = compile_and_run(<<~RUBY)[:sim]
      $g = { 1 => 2 }
      $g = 9
      $DM0 = $g
    RUBY

    assert_equal 9, sim.devices[1].read_u16(0)
  end

  # 逆向き。整数の後にハッシュを入れても 2 ワードとも書かれる
  def test_a_general_global_takes_a_hash_after_an_integer
    sim = compile_and_run(<<~RUBY)[:sim]
      $g = 1
      $g = { 5 => 6 }
      $DM0 = $g[5]
    RUBY

    assert_equal 6, sim.devices[1].read_u16(0)
  end

  # デバイス族への参照も 2 ワード使う
  def test_a_general_global_keeps_a_device_family
    sim = compile_and_run(<<~RUBY)[:sim]
      $DM50 = 3
      $g = $DM
      $DM0 = $g[50]
    RUBY

    assert_equal 3, sim.devices[1].read_u16(0)
  end

  # === 配列をデバイスへ写す ===
  #
  # 刻みは幅で決まる。ビットデバイスは 1 ワードが 16 ビットにあたる。
  # 個別ビット (幅なし) には書けない

  # 止まることを確かめる用。compile_and_run は完走を前提にしている
  def run_until_it_stops(source)
    rb_file = Tempfile.new(["stop", ".rb"], FaRuby::TempDir.path)
    rb_file.write(source)
    rb_file.close
    mrb_path = rb_file.path.sub(/.rb$/, ".mrb")
    assert system(@mrbc, "-o", mrb_path, rb_file.path), "mrbc に失敗"

    parser = FaRuby::MrbParser.new(File.binread(mrb_path)).parse
    sim = FaRuby::KvVmSimulator.new
    sim.load_irep_and_run(parser.irep)
    sim
  ensure
    [rb_file&.path, mrb_path].each { |f| File.delete(f) if f && File.exist?(f) }
  end

  def test_an_array_writes_consecutive_words
    sim = compile_and_run(<<~RUBY)[:sim]
      a = [11, 22, 33]
      $DM100 = a
    RUBY

    assert_equal [11, 22, 33], (0..2).map { |i| sim.devices[1].read_u16(100 + i) }
  end

  # .L は 2 ワードずつ進む
  def test_a_wide_array_steps_by_two_words
    sim = compile_and_run(<<~RUBY)[:sim]
      a = [1, 2, 3]
      $DM100L = a
    RUBY

    assert_equal [1, 2, 3], (0..2).map { |i| sim.devices[1].read_s32(100 + i * 2) }
  end

  def test_an_array_of_floats
    sim = compile_and_run(<<~RUBY)[:sim]
      a = [1.5, 2.5]
      $DM100F = a
    RUBY

    bits = (0..1).map { |i| sim.devices[1].read_u32(100 + i * 2) }

    assert_equal [1.5, 2.5], bits.map { |b| [b].pack("L").unpack1("f") }
  end

  # 添字を付けた形も同じ
  def test_an_indexed_array_write
    sim = compile_and_run(<<~RUBY)[:sim]
      a = [7, 8]
      i = 0
      $DML[100 + i] = a
    RUBY

    assert_equal [7, 8], (0..1).map { |i| sim.devices[1].read_s32(100 + i * 2) }
  end

  # ビットデバイスは 1 ワードが 16 ビット。$MRL なら 32 ビットずつ進む。
  # 書いたものを faRuby 自身で読み戻して確かめる
  def test_an_array_to_a_bit_device_with_a_width
    sim = compile_and_run(<<~RUBY)[:sim]
      a = [5, 6]
      i = 0
      $MRL[64 + i] = a
      $DM100L = $MRL[64]
      $DM102L = $MRL[96]
    RUBY

    assert_equal [5, 6], [sim.devices[1].read_s32(100), sim.devices[1].read_s32(102)]
  end

  # 個別ビットには書けない。1 要素が何ビットか決まらない
  def test_an_array_to_a_plain_bit_device_stops_the_vm
    sim = run_until_it_stops(<<~RUBY)
      a = [1, 0]
      i = 0
      $MR[64 + i] = a
    RUBY

    assert_equal FaRuby::VmConstants::VM_ERROR, sim.status
  end

  # 数値でない要素があると止まる。入れ子の書き出し方は決めていない
  def test_an_array_with_a_string_stops_the_vm
    sim = run_until_it_stops(<<~RUBY)
      a = [1, "x"]
      $DM100 = a
    RUBY

    assert_equal FaRuby::VmConstants::VM_ERROR, sim.status
  end

  # ハッシュは鍵の並べ方が決まらない
  def test_a_hash_to_a_device_stops_the_vm
    sim = run_until_it_stops(<<~RUBY)
      h = { 1 => 2 }
      $DM100 = h
    RUBY

    assert_equal FaRuby::VmConstants::VM_ERROR, sim.status
  end

  # 空の配列は何も書かない
  def test_an_empty_array_writes_nothing
    sim = compile_and_run(<<~RUBY)[:sim]
      $DM100 = 99
      a = []
      $DM100 = a
    RUBY

    assert_equal 99, sim.devices[1].read_u16(100)
  end

  # === デバイスから配列へ ($DML[100, 3]) ===
  #
  # 引数 2 個の `[]` はメソッド呼び出しで、OP_GETIDX とは別経路。
  # Ruby の a[i, n] に合わせて、個数が負なら nil、0 なら空の配列

  def test_a_slice_reads_consecutive_words
    sim = compile_and_run(<<~RUBY)[:sim]
      $DM100 = [11, 22, 33]
      a = $DM[100, 3]
      $DM200 = a.length
      $DM201 = a[0]
      $DM202 = a[2]
    RUBY

    assert_equal [3, 11, 33], (0..2).map { |i| sim.devices[1].read_u16(200 + i) }
  end

  # .L は 2 ワードずつ進む。書く向きと同じ規則
  def test_a_wide_slice_steps_by_two_words
    sim = compile_and_run(<<~RUBY)[:sim]
      $DM100L = [7, 8]
      a = $DML[100, 2]
      $DM200 = a[0]
      $DM201 = a[1]
    RUBY

    assert_equal [7, 8], (0..1).map { |i| sim.devices[1].read_u16(200 + i) }
  end

  def test_a_slice_of_zero_is_an_empty_array
    sim = compile_and_run(<<~RUBY)[:sim]
      a = $DM[100, 0]
      $DM200 = a.length
    RUBY

    assert_equal 0, sim.devices[1].read_u16(200)
  end

  # Ruby の a[i, -1] は nil
  def test_a_negative_count_is_nil
    sim = compile_and_run(<<~RUBY)[:sim]
      a = $DM[100, -1]
      $DM200 = 0
      if a == nil
        $DM200 = 1
      end
    RUBY

    assert_equal 1, sim.devices[1].read_u16(200)
  end

  # 1 スロットの容量を超える個数
  def test_a_slice_past_the_capacity_stops_the_vm
    sim = run_until_it_stops("a = $DM[100, #{FaRuby::MemoryLayout.default.max_array_len + 1}]\n")

    assert_equal FaRuby::VmConstants::VM_ERROR, sim.status
  end

  # ビットデバイスは 1 ワードが 16 ビット
  def test_a_slice_from_a_bit_device_with_a_width
    sim = compile_and_run(<<~RUBY)[:sim]
      $MRL[64] = [5, 6]
      a = $MRL[64, 2]
      $DM200 = a[0]
      $DM201 = a[1]
    RUBY

    assert_equal [5, 6], (0..1).map { |i| sim.devices[1].read_u16(200 + i) }
  end

  # 個別ビットは 1 要素が何ビットか決まらない
  def test_a_slice_from_a_plain_bit_device_stops_the_vm
    sim = run_until_it_stops("a = $MR[64, 2]\n")

    assert_equal FaRuby::VmConstants::VM_ERROR, sim.status
  end

  # 配列の部分取り出し (Ruby の a[1, 2]) は入れていない
  def test_a_slice_of_an_array_stops_the_vm
    sim = run_until_it_stops(<<~RUBY)
      b = [1, 2, 3]
      c = b[1, 2]
    RUBY

    assert_equal FaRuby::VmConstants::VM_ERROR, sim.status
  end

  # === 添字によるデバイスアクセス ===
  #
  # $DM100 はコンパイル時にアドレスが確定するため、実行時に計算した
  # アドレスを読み書きできない。裸の $DM に添字を付けて解決する。

  def test_device_index_write_and_read_in_a_loop
    source = <<~RUBY
      i = 0
      while i < 5
        $DM[600 + i] = i * 10
        i = i + 1
      end
      sum = 0
      i = 0
      while i < 5
        sum = sum + $DM[600 + i]
        i = i + 1
      end
    RUBY
    result = compile_and_run(source)
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    assert_equal [0, 10, 20, 30, 40], (0..4).map { |i| dm.read_s16(600 + i) }
    assert_equal 100, result[:locals]["sum"]
  end

  def test_device_index_honours_the_width_suffix
    result = compile_and_run("$DML[612] = 70000\n")
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    assert_equal 70_000, dm.read_s32(612)
  end

  # 範囲外は黙って別の場所を読み書きしてしまうため、VM を止める
  def test_device_index_out_of_range_stops_the_vm
    [-1, 70_000].each do |index|
      sim = run_expecting_error("$DM[#{index}] = 1\n")
      assert_equal FaRuby::VmConstants::VM_ERROR, sim.status, "添字 #{index}"
    end
  end

  # 幅サフィックスを付けると、そのビットから連続したビット列を整数として扱う
  # (実機で確認済み。1ビット刻みでチャンネル境界に揃っていなくてよい)
  def test_bit_device_with_a_width_reads_a_bit_field
    source = <<~RUBY
      $MR[64] = true
      $MR[65] = true
      $MR[66] = true
      a = $MRL[64]
    RUBY
    result = compile_and_run(source)

    assert_equal 7, result[:locals]["a"], "下位3ビットが立つ"
  end

  def test_bit_device_with_a_width_writes_a_bit_field
    result = compile_and_run("$MRU[80] = 6\n")
    mr = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_MR]

    assert_equal [0, 1, 1, 0], (80..83).map { |n| mr.read_u16(n) }, "6 = 0b110"
  end

  # チャンネル境界に揃っていない位置から読める
  def test_bit_field_can_start_anywhere
    source = <<~RUBY
      $MR[17] = true
      $MR[20] = true
      a = $MRU[17]
    RUBY
    result = compile_and_run(source)

    assert_equal 9, result[:locals]["a"], "bit0 と bit3"
  end

  # ビットデバイスも同じ経路。添字はデバイス番号 (MR400 は 64)
  def test_device_index_works_for_bit_devices
    source = <<~RUBY
      $MR[64] = true
      $MR[65] = false
      $MR[66] = true
    RUBY
    result = compile_and_run(source)
    mr = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_MR]

    assert_equal [1, 0, 1], [64, 65, 66].map { |n| mr.read_u16(n) }
  end

  # === インスタンス変数 ===

  # **`@foo` が読み書きできること。** mrbc から通して確かめます
  def test_an_instance_variable_holds_a_value
    result = compile_and_run("@n = 0\n@n = @n + 1\n$DM100 = @n\n")

    assert_equal 1, result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s16(100)
  end

  # **メソッドの中も同じ self なので、同じ `@n` が見えること**
  #
  # faRuby にクラスは無いので、トップレベルもメソッドの中も self は `main`
  # です。Ruby でも同じで、ここが「名前ごとに 1 枠で足りる」根拠です。
  def test_a_method_sees_the_same_instance_variable
    result = compile_and_run(<<~RUBY)
      @n = 0
      def bump
        @n = @n + 1
      end
      bump
      bump
      bump
      $DM101 = @n
    RUBY

    assert_equal 3, result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s16(101)
  end

  # ブロックの中からも同じもの
  def test_a_block_sees_the_same_instance_variable
    result = compile_and_run("@sum = 0\n5.times { |i| @sum = @sum + i }\n$DM102 = @sum\n")

    assert_equal 10, result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s16(102)
  end

  # 値スロットなので**どの型でも持てる** (配列・文字列・実数)
  def test_an_instance_variable_holds_any_type
    result = compile_and_run(<<~RUBY)
      @a = [1, 2, 3]
      @s = "abc"
      @f = 1.5
      $DM103 = @a.length
      $DM104 = @s.length
      $DM105 = 1 if @f > 1.0
    RUBY
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    assert_equal 3, dm.read_s16(103)
    assert_equal 3, dm.read_s16(104)
    assert_equal 1, dm.read_s16(105)
  end

  # **`nil` から始まるので `||=` が効くこと**
  #
  # デバイスに割り付けた変数との違いです。デバイスは数値しか持てないので
  # 読んだ 0 が真になり、`||=` が一度も代入されません
  # (README の「変数を実デバイスにする」)。
  def test_or_assign_works_on_an_instance_variable
    result = compile_and_run("@once ||= 7\n$DM106 = @once\n")

    assert_equal 7, result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s16(106)
  end

  # `$n` と `@n` は別のもの
  def test_a_global_and_an_instance_variable_do_not_collide
    result = compile_and_run("$n = 1\n@n = 2\n$DM107 = $n\n$DM108 = @n\n")
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    assert_equal 1, dm.read_s16(107)
    assert_equal 2, dm.read_s16(108)
  end

  # === 名前が 256 を超える (OP_EXT2) ===

  # **1 つの irep が 256 個を超える名前を持てること**
  #
  # mruby はオペランド b が 255 を超えると前置命令 `OP_EXT2` を出して b を
  # 2 バイトにします (実測: 256 個目の `$v256 = 256` から)。VM が旗を見て
  # 2 バイト目を読むので、**名前の 256 の壁はありません**。残る上限は
  # シンボル表の大きさ (`max_symbols`) だけです。
  #
  # **ここを通さないと、256 個目から静かに壊れます** — 1 バイトで読むと
  # 以降の命令の切れ目が全部ずれます。
  def test_more_than_256_names_in_one_irep
    source = (1..280).map { |i| "$v#{i} = #{i}" }.join("\n")
    source += "\n$DM100 = $v256\n$DM101 = $v279 + $v280\n"
    result = compile_and_run(source)
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    assert_operator result[:irep].symbols.size, :>, 256, "1 つの irep の名前"
    assert_equal 256, dm.read_s16(100), "256 個目より後の名前も読める"
    assert_equal 559, dm.read_s16(101), "読んで足せる"
  end

  # === デバイスの割り付け ===

  # **割り付けた名前が実デバイスに届くこと。** mrbc から通して確かめます
  #
  # 表はホスト側だけのものなので、間違っていても生成は通り、**別のデバイスを
  # 書きながら動きます。** ここで値の行き先そのものを見ます。
  def test_a_mapped_name_reaches_the_real_device
    syntax = FaRuby::DeviceSyntax.new(
      FaRuby::DeviceSet.keyence,
      mapping: { "motor" => "MR101", "count" => "DM1040", "speed" => "DM1041L" }
    )
    result = compile_and_run(<<~RUBY, device_syntax: syntax)
      $motor = true
      $count = 7
      $speed = 100000
    RUBY
    devices = result[:sim].devices

    # MR101 は番号 17 (チャンネル 1 のビット 1)
    assert_equal 1, devices[FaRuby::VmConstants::DEVICE_TYPE_MR].read_u16(17)
    assert_equal 7, devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s16(1040)
    # 幅は割り付け先に付いている。2 ワードで入ること
    assert_equal 100_000, devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s32(1041)
  end

  # **割り付けた名前を添字で引けること。** 基点が 0 でないデバイス族です
  #
  # `$DM[i]` は DM0 からですが、`map "regs", "DM1100", 8` と書けば
  # `$regs[0]` が DM1100 になります。**VM には足すものがありません** —
  # 添字はデバイス番号にそのまま足され、種別と基点は実行時にシンボル表から
  # 引いているので、表の項目を変えるだけで済みます。
  def test_a_mapped_range_is_read_and_written_by_index
    syntax = FaRuby::DeviceSyntax.new(FaRuby::DeviceSet.keyence,
                                      mapping: { "regs" => ["DM1100", 8] })
    result = compile_and_run(<<~RUBY, device_syntax: syntax)
      $regs[0] = 11
      $regs[7] = 77
      8.times { |i| $regs[i] = $regs[i] + i }
      $DM1200 = $regs[7]
    RUBY
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    assert_equal [11, 1, 2, 3, 4, 5, 6, 84], (1100..1107).map { |a| dm.read_s16(a) }
    assert_equal 84, dm.read_s16(1200)
  end

  # **オブジェクトごとに別のデバイスを割り付けられること**
  #
  # 幅を付けた名前は住所ではなく**ハンドル** (`TT_DEVICE`) になるので、`@` に
  # 持たせられます。インスタンス変数はオブジェクトごとに別なので、同じクラスから
  # 作った 2 台が別のデバイスを叩きます。**VM には足すものがありません。**
  #
  # 表に平らな名前で載せると 1 本のデバイスになり、2 台で押し合います
  # (下の test_a_flat_mapped_name_is_shared_by_every_instance)。
  def test_two_objects_drive_different_devices
    syntax = FaRuby::DeviceSyntax.new(
      FaRuby::DeviceSet.keyence,
      mapping: { "cyl1_out" => ["DM1300", 1], "cyl1_sen" => ["DM1310", 1],
                 "cyl2_out" => ["DM1320", 1], "cyl2_sen" => ["DM1330", 1] }
    )
    result = compile_and_run(<<~RUBY, device_syntax: syntax)
      class Cyl
        def initialize(out, sen)
          @out = out
          @sen = sen
        end

        def out=(v)
          @out[0] = v
        end

        def sen
          @sen[0]
        end
      end

      a = Cyl.new($cyl1_out, $cyl1_sen)
      b = Cyl.new($cyl2_out, $cyl2_sen)

      $cyl1_sen[0] = 7
      $cyl2_sen[0] = 9

      a.out = 11
      b.out = 22

      $DM1200 = a.sen
      $DM1201 = b.sen
    RUBY
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    assert_equal 11, dm.read_s16(1300), "1 台目の出力"
    assert_equal 22, dm.read_s16(1320), "2 台目の出力"
    assert_equal [7, 9], [dm.read_s16(1200), dm.read_s16(1201)],
                 "それぞれのセンサをメソッドの中から読む"
  end

  # **ビットデバイスのハンドルも持てること**
  #
  # **添字で 1 ビットを読む形 (`@bit[0]`) はここだけが通り道です。** 書き込みと
  # 幅サフィックス付きの読み (`$MRL[64]`) は前から通っていましたが、1 ビットの
  # 読みは生成コードの作りだけが根拠でした。
  def test_an_object_holds_a_bit_device_handle
    syntax = FaRuby::DeviceSyntax.new(
      FaRuby::DeviceSet.keyence,
      mapping: { "lamp1" => ["MR100", 1], "lamp2" => ["MR200", 1] }
    )
    result = compile_and_run(<<~RUBY, device_syntax: syntax)
      class Lamp
        def initialize(bit)
          @bit = bit
        end

        def on
          @bit[0] = true
        end

        def on?
          @bit[0]
        end
      end

      a = Lamp.new($lamp1)
      b = Lamp.new($lamp2)
      a.on

      $DM1210 = a.on? ? 1 : 0
      $DM1211 = b.on? ? 1 : 0
    RUBY
    mr = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_MR]
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    # MR100 は番号 16、MR200 は 32 (チャンネル × 16 + ビット)
    assert_equal 1, mr.read_u16(16), "1 台目を点けた"
    assert_equal 0, mr.read_u16(32), "2 台目は点いていない"
    assert_equal [1, 0], [dm.read_s16(1210), dm.read_s16(1211)],
                 "添字で 1 ビットを読む"
  end

  # **平らな名前は 1 本のデバイスです。** インスタンスをまたいで共有します
  #
  # 名前からデバイスを引くのはオブジェクトごとの割り当てより先なので
  # (`PlcCodegen#symbol_mapping`)、クラスの中の `@shared` も同じ 1 本を
  # 指します。**2 台で分けたいときはハンドルを渡します** (上)。
  def test_a_flat_mapped_name_is_shared_by_every_instance
    syntax = FaRuby::DeviceSyntax.new(FaRuby::DeviceSet.keyence,
                                      mapping: { "shared" => "DM1340" })
    result = compile_and_run(<<~RUBY, device_syntax: syntax)
      class Box
        def put(v)
          @shared = v
        end

        def get
          @shared
        end
      end

      a = Box.new
      b = Box.new
      a.put(3)
      b.put(9)

      $DM1220 = a.get
    RUBY
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    assert_equal 9, dm.read_s16(1340), "後に書いた方が残る"
    assert_equal 9, dm.read_s16(1220), "1 台目から読んでも同じ 1 本"
  end

  # **範囲の外は止まりません。** 今のところ隣のデバイスを書きます
  #
  # 添字は実行時に決まり、デバイス参照が持てるのはベースアドレスと種別・幅
  # だけです。ワード数を実行時に見るには、シンボル表のエントリ (4 ワード、
  # 予備なし) を広げることになり、固定領域の配置が全部ずれます。
  # **分かっている穴なので形で留めておきます** (ロードマップに項目がある)。
  def test_an_index_past_the_range_is_not_stopped_yet
    syntax = FaRuby::DeviceSyntax.new(FaRuby::DeviceSet.keyence,
                                      mapping: { "regs" => ["DM1100", 8] })
    result = compile_and_run("$regs[8] = 99\n", device_syntax: syntax)

    assert_equal 99, result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s16(1108)
  end

  # **ふつうの変数も実デバイスにできること。** 足すものは何もありません
  #
  # 割り付け表に書けばシンボル表の項目がデバイスになるだけで、汎用グローバルの
  # 枠 (`max_globals`) も使いません。デバイスなので `load` で消えず、
  # インスタンスをまたいで共有でき、ラダーや表示器からも見えます。
  def test_a_plain_variable_can_become_a_device
    syntax = FaRuby::DeviceSyntax.new(FaRuby::DeviceSet.keyence,
                                      mapping: { "counter" => "DM1050" })
    result = compile_and_run(<<~RUBY, device_syntax: syntax)
      $counter = 0
      3.times { $counter = $counter + 1 }
    RUBY

    assert_equal 3, result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s16(1050)
  end

  # 割り付けても**デバイスの決まりがそのまま効く**こと
  #
  # 配列は連続したデバイスへ並び、文字列は文字で入り、実数は 0 方向へ
  # 切り捨てられます。割り付けは名前の読み替えだけなので当然ですが、
  # 「変数を実デバイスにすると配列と文字列が持てなくなる」と考えていたので
  # 確かめました。**持てます。**
  def test_a_mapped_variable_keeps_the_device_rules
    syntax = FaRuby::DeviceSyntax.new(
      FaRuby::DeviceSet.keyence,
      mapping: { "list" => "DM1060", "name" => "DM1056", "ratio" => "DM1064" }
    )
    result = compile_and_run(<<~RUBY, device_syntax: syntax)
      $list = [1, 2, 3]
      $name = "abc"
      $ratio = 1.5
    RUBY
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    assert_equal [1, 2, 3], (1060..1062).map { |a| dm.read_s16(a) }
    assert_equal [0x6162, 0x6300], (1056..1057).map { |a| dm.read_u16(a) }
    assert_equal 1, dm.read_s16(1064)
  end

  # **`nil` は入れられません。** デバイスは数値しか持てないので 0 になります
  #
  # 止めてはいません。リテラルの `= nil` はバイトコードから見つけられるので
  # コンパイル時に弾ける見込みですが、まだ入れていません。
  def test_nil_through_a_mapped_name_becomes_zero
    syntax = FaRuby::DeviceSyntax.new(FaRuby::DeviceSet.keyence,
                                      mapping: { "flag" => "DM1054" })
    result = compile_and_run("$flag = nil\n", device_syntax: syntax)

    assert_equal 0, result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s16(1054)
  end

  # **`||=` は実デバイスでは働きません。** 落とし穴なので形で留めておきます
  #
  # デバイスから読んだ 0 は Ruby では真なので、`$once ||= 7` は一度も代入
  # されません。汎用グローバルなら `nil` から始まるので 7 が入ります。
  # **同じプログラムが割り付け表の有無で違う結果になる**唯一の形です。
  def test_or_assign_never_fires_on_a_device
    syntax = FaRuby::DeviceSyntax.new(FaRuby::DeviceSet.keyence,
                                      mapping: { "once" => "DM1052" })
    result = compile_and_run("$once ||= 7\n", device_syntax: syntax)

    assert_equal 0, result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s16(1052)
  end

  # **`@` でも実デバイスに届くこと。** 写して回す手順を書かずに済む形
  #
  # 入力を `@` に写してから使う書き方 (`read_inputs` / `write_outputs`) が
  # 要らなくなります。`@` が指すのは `main` のインスタンス変数 1 つだけなので、
  # 名前からデバイスを引いて構いません。
  def test_a_mapped_instance_variable_reaches_the_real_device
    syntax = FaRuby::DeviceSyntax.new(
      FaRuby::DeviceSet.keyence,
      mapping: { "lamp" => "MR101", "count" => "DM1040" }
    )
    result = compile_and_run(<<~RUBY, device_syntax: syntax)
      @lamp = true
      @count = 7
      $DM1044 = 1 if @lamp
      $DM1045 = @count
    RUBY
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    # MR101 は番号 17 (チャンネル 1 のビット 1)
    assert_equal 1, result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_MR].read_u16(17)
    assert_equal 7, dm.read_s16(1040)
    # 読み直しても同じものを指す
    assert_equal 1, dm.read_s16(1044)
    assert_equal 7, dm.read_s16(1045)
  end

  # **枠を使わないこと。** 表に載せた `@` は値スロットを取らない
  def test_a_mapped_instance_variable_takes_no_slot
    syntax = FaRuby::DeviceSyntax.new(FaRuby::DeviceSet.keyence,
                                      mapping: { "count" => "DM1040" })
    result = compile_and_run("@count = 7\n@timer = 1\n", device_syntax: syntax)
    codegen = FaRuby::PlcCodegen.new(result[:irep], device_syntax: syntax)

    assert_equal 1, codegen.general_global_count, "@timer のぶんだけ残る"
  end

  # 表に無い `@` は変数のまま。`nil` も `||=` も Ruby どおり
  def test_an_unmapped_instance_variable_keeps_or_assign
    syntax = FaRuby::DeviceSyntax.new(FaRuby::DeviceSet.keyence,
                                      mapping: { "count" => "DM1040" })
    result = compile_and_run(<<~RUBY, device_syntax: syntax)
      @timer ||= 7
      $DM1046 = @timer
    RUBY

    assert_equal 7, result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM].read_s16(1046)
  end

  # 割り付けた名前と実デバイスは混ぜて書ける (表は任意)
  def test_a_mapped_name_and_a_real_device_live_together
    syntax = FaRuby::DeviceSyntax.new(FaRuby::DeviceSet.keyence,
                                      mapping: { "count" => "DM1040" })
    result = compile_and_run("$count = 7\n$DM1044 = 42\n", device_syntax: syntax)
    dm = result[:sim].devices[FaRuby::VmConstants::DEVICE_TYPE_DM]

    assert_equal 7,  dm.read_s16(1040)
    assert_equal 42, dm.read_s16(1044)
  end

  private

  # エラー停止することを期待して実行する (compile_and_run は完了を要求する)
  def run_expecting_error(source)
    rb_file = Tempfile.new(["test", ".rb"], FaRuby::TempDir.path)
    rb_file.write(source)
    rb_file.close
    mrb_path = rb_file.path.sub(/\.rb$/, ".mrb")

    begin
      assert system(@mrbc, "-o", mrb_path, rb_file.path)
      irep = FaRuby::MrbParser.new(File.binread(mrb_path)).parse.irep
      sim = FaRuby::KvVmSimulator.new
      sim.load_irep_and_run(irep)
      sim
    ensure
      rb_file.unlink
      File.delete(mrb_path) if File.exist?(mrb_path)
    end
  end

  def find_mrbc
    MRBC_PATHS.each do |path|
      return path if File.exist?(path)
    end
    nil
  end

  # Ruby ソースをコンパイル・パース・シミュレーション実行し、ローカル変数の値を返す
  # クロックパルスの値スロットを、生成スクリプトが書くのと同じ形で置く
  def write_clock(sim, period, on)
    tag = on ? FaRuby::VmConstants::TT_TRUE : FaRuby::VmConstants::TT_FALSE
    sim.em.write_u16(layout.clock_value_addr(period),
                     FaRuby::VmConstants::TT_CANONICAL_VALUE.fetch(tag))
    sim.em.write_u16(layout.clock_tag_addr(period), tag)
  end

  # ブロックを渡すと、走らせる直前のシミュレータを触れる。
  # 生成スクリプトが用意する値 (経過時間・クロックパルス) を置くのに使う。
  def compile_and_run(source, device_syntax: nil, &before_run)
    # 一時ファイルに書き出し
    rb_file = Tempfile.new(["test", ".rb"], FaRuby::TempDir.path)
    rb_file.write(source)
    rb_file.close

    mrb_path = rb_file.path.sub(/\.rb$/, ".mrb")

    begin
      # mrbc でコンパイル
      success = system(@mrbc, "-o", mrb_path, rb_file.path)
      raise "mrbc compilation failed" unless success

      # パースして実行
      data = File.binread(mrb_path)
      parser = FaRuby::MrbParser.new(data).parse
      sim = if device_syntax
              FaRuby::KvVmSimulator.new(device_syntax: device_syntax)
            else
              FaRuby::KvVmSimulator.new
            end
      before_run&.call(sim)
      sim.load_irep_and_run(parser.irep)

      assert_equal 2, sim.status, "VM should finish (status=2)"

      # ローカル変数名を推測 (R[1]から順に source 内の代入文の左辺)
      var_names = source.scan(/^\s*(\w+)\s*=/).flatten.uniq
      locals = {}
      var_names.each_with_index do |name, i|
        locals[name] = sim.reg(i + 1)  # R[0]=self, R[1]=first local
      end

      { locals: locals, sim: sim, irep: parser.irep }
    ensure
      rb_file.unlink
      File.delete(mrb_path) if File.exist?(mrb_path)
    end
  end
end
