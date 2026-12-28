# frozen_string_literal: true

require "minitest/autorun"
require "tempfile"

require_relative "../simulator/kv_vm_simulator"
require_relative "temp_dir"

# クラス
#
# **足りなかったのは 3 命令だけでした** — `OP_CLASS` / `OP_EXEC` /
# `OP_GETCONST`。クラス本体はふつうの irep で、中身は `OP_TCLASS` /
# `OP_METHOD` / `OP_DEF` という `def` と同じ並びです。
#
# 作り直しになったのはメソッド表で、1 本 (名前 → irep) から **クラス × 名前**
# になりました。呼ぶ側はレシーバのクラスを知らないので、探索は実行時です。
#
# `new` も入りました (段階 2)。**インスタンス変数はまだクラスごとでは
# なく共有です** (段階 3)。設計は [クラスの計画](../doc/classes.md)。
class TestClasses < Minitest::Test
  include FaRuby::VmConstants

  MRBC_PATHS = [
    "C:/mruby-build/mruby/build/host/bin/mrbc.exe",
    File.expand_path("../../mruby/build/host/bin/mrbc.exe", __dir__),
    File.expand_path("../../mruby/build/host/bin/mrbc", __dir__),
  ].freeze

  def setup
    @mrbc = MRBC_PATHS.find { |p| File.executable?(p) }
    skip "mrbc not found" unless @mrbc
  end

  def layout = FaRuby::MemoryLayout.default

  # --- 道具 ---

  def compile(source)
    Dir.mktmpdir do |dir|
      rb = File.join(dir, "c.rb")
      mrb = File.join(dir, "c.mrb")
      File.write(rb, source, encoding: "utf-8")
      assert system(@mrbc, "-o", mrb, rb, out: File::NULL, err: File::NULL),
             "mrbc に失敗しました"
      return FaRuby::MrbParser.new(File.binread(mrb)).parse.irep
    end
  end

  def run_source(source)
    irep = compile(source)
    sim = FaRuby::KvVmSimulator.new
    sim.load_irep_and_run(irep, max_steps: 50_000)
    [sim, FaRuby::PlcCodegen.new(irep)]
  end

  def error_of(sim) = sim.em.read_u16(layout.error_addr)

  def dm0(sim) = sim.devices[DEVICE_TYPE_DM].read_s16(0)

  # クラス番号の行に入っている (名前 ID => irep) の組
  def row(sim, class_number)
    (0...layout.max_methods).each_with_object({}) do |id, acc|
      irep = sim.em.read_u16(layout.method_table_addr(class_number, id))
      acc[id] = irep unless irep == METHOD_UNDEFINED
    end
  end

  # --- クラスの定義 ---

  def test_a_class_definition_runs_to_the_end
    sim, = run_source(<<~RUBY)
      class Counter
        def up
          1
        end
      end
      $DM0 = 7
    RUBY

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 7, dm0(sim)
  end

  # **メソッドはそのクラスの行に入ります。** main (0 行目) ではありません
  def test_a_method_lands_in_its_own_class_row
    sim, codegen = run_source(<<~RUBY)
      class Counter
        def up
          1
        end
      end
    RUBY

    number = codegen.class_numbers.fetch("Counter")

    assert_equal 1, number, "最初のクラスは 1 番 (0 番は main)"
    assert_equal 1, row(sim, number).size, "Counter の行に 1 つ入っていない"
    assert_empty row(sim, CLASS_MAIN), "main の行に入ってしまっている"
  end

  # トップレベルの `def` は main の行
  def test_a_top_level_def_lands_in_the_main_row
    sim, = run_source(<<~RUBY)
      def top_level
        9
      end
      $DM0 = top_level
    RUBY

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 9, dm0(sim)
    assert_equal 1, row(sim, CLASS_MAIN).size
  end

  # **これが作り直しの理由です。** 1 本の表では同じ名前で衝突しました
  def test_two_classes_may_define_the_same_name
    sim, codegen = run_source(<<~RUBY)
      class A
        def value
          1
        end
      end
      class B
        def value
          2
        end
      end
    RUBY

    a = row(sim, codegen.class_numbers.fetch("A"))
    b = row(sim, codegen.class_numbers.fetch("B"))

    assert_equal 1, a.size
    assert_equal 1, b.size
    assert_equal a.keys, b.keys, "名前の ID は同じ"
    refute_equal a.values, b.values, "行が違うので別の irep を指す"
  end

  # クラスとトップレベルが混ざっても行が分かれる
  def test_classes_and_the_top_level_keep_separate_rows
    sim, codegen = run_source(<<~RUBY)
      class Counter
        def up
          1
        end
        def down
          2
        end
      end
      def top_level
        9
      end
      $DM0 = top_level
    RUBY

    assert_equal 9, dm0(sim)
    assert_equal 2, row(sim, codegen.class_numbers.fetch("Counter")).size
    assert_equal 1, row(sim, CLASS_MAIN).size
  end

  # --- 型タグ ---

  # `OP_TCLASS` は self を返す。クラス本体ではそのクラス
  def test_the_target_class_inside_a_body_is_the_class
    source = FaRuby::KvsGenerator.new.source
    branch = source[/定義先は self。クラス本体では.*?\n.*?\n.*?\n/m]

    refute_nil branch, "OP_TCLASS が self を写していない"
  end

  # クラスは実行時に作らない。番号をシンボル表から読むだけ
  def test_a_class_is_not_built_at_run_time
    source = FaRuby::KvsGenerator.new.source

    assert_includes source, "#{TT_CLASS}", "TT_CLASS を置いていない"
    assert_includes source, "クラス番号"
  end

  # --- 上限 ---

  # **0 行目は main なので、クラスは max_classes - 1 まで**
  def test_too_many_classes_stops_before_transfer
    names = (1..layout.max_classes).map { |i| "class C#{i}\nend\n" }.join
    irep = compile(names)

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(irep).validate!
    end

    assert_includes error.message, "クラスの数"
  end

  def test_one_less_than_the_limit_passes
    names = (1...layout.max_classes).map { |i| "class C#{i}\nend\n" }.join

    FaRuby::PlcCodegen.new(compile(names)).validate!
  end

  # --- new ---

  # **`new` はただの `OP_SEND`** です。レシーバがクラスの組み込みメソッド
  def test_new_returns_an_object_and_its_method_runs
    sim, = run_source(<<~SRC)
      class Counter
        def up
          7
        end
      end
      c = Counter.new
      $DM0 = c.up
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 7, dm0(sim)
  end

  # **`initialize` があれば呼びます。** 引数の数は `OP_ENTER` が見ます
  def test_initialize_runs_with_its_arguments
    sim, = run_source(<<~SRC)
      class Counter
        def initialize(n)
          @n = n
        end
        def value
          @n
        end
      end
      c = Counter.new(5)
      $DM0 = c.value
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 5, dm0(sim), "initialize が走っていない"
  end

  # **戻り値で上書きされないこと。** initialize の戻り値ではなくオブジェクト
  def test_new_returns_the_object_not_initializes_value
    sim, = run_source(<<~SRC)
      class Counter
        def initialize
          99
        end
        def up
          7
        end
      end
      $DM0 = Counter.new.up
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 7, dm0(sim), "initialize の戻り値がオブジェクトを上書きした"
  end

  # オブジェクトはプールのスロットを 1 つ使う
  def test_an_object_takes_one_pool_slot
    sim, = run_source(<<~SRC)
      class Counter
        def up
          1
        end
      end
      a = Counter.new
      b = Counter.new
      $DM0 = a.up + b.up
    SRC

    assert_equal 2, dm0(sim)
    assert_equal 2, sim.em.read_u16(layout.array_sp_addr), "スロットを 2 つ使っていない"
  end

  # **レシーバがクラスでなければ `new` は呼べません**
  def test_new_on_a_non_class_stops
    sim, = run_source("$DM0 = 1.new\n")

    assert_equal VM_ERROR, sim.status
    assert_equal 4, error_of(sim), "レシーバの型エラーで止まらない"
  end

  # --- `@` の下ごしらえ (段階 3 の前半) ---
  #
  # **ホストは木をたどれるので、実行時に探す必要がありません。** まだ VM は
  # これを使っていません (`@` は共有のまま)。

  def test_the_host_knows_which_class_owns_each_irep
    _sim, codegen = run_source(<<~SRC)
      class Counter
        def initialize
          @n = 1
        end
        def value
          @n
        end
      end
      class Other
        def initialize
          @label = 2
        end
        def label
          @label
        end
      end
    SRC

    counter = codegen.class_numbers.fetch("Counter")
    other = codegen.class_numbers.fetch("Other")
    owners = codegen.class_of_irep

    assert_equal CLASS_MAIN, owners[0], "トップレベルは main"
    assert_includes owners.values, counter
    assert_includes owners.values, other
    # 本体もメソッドも同じクラスのもの
    assert_equal 3, owners.values.count(counter), "クラス本体と 2 つのメソッド"
  end

  # **`@n` が何番目かはコンパイル時に決まります**
  def test_instance_variables_are_numbered_per_class
    _sim, codegen = run_source(<<~SRC)
      class Counter
        def initialize(n)
          @n = n
          @max = 10
        end
        def value
          @n
        end
      end
      class Other
        def initialize
          @label = 1
        end
        def label
          @label
        end
      end
      @top = 3
      $DM0 = @top
    SRC

    counter = codegen.ivar_indexes.fetch(codegen.class_numbers.fetch("Counter"))
    other = codegen.ivar_indexes.fetch(codegen.class_numbers.fetch("Other"))

    assert_equal({ "@n" => 0, "@max" => 1 }, counter)
    assert_equal({ "@label" => 0 }, other)
    refute_includes codegen.ivar_indexes.keys, CLASS_MAIN,
                    "トップレベルの @top は変数のまま"
  end
  # --- オブジェクトごとの `@` (段階 3) ---

  # **これが段階 3 の目的です。** 2 つのインスタンスが別の値を持つ
  def test_two_objects_keep_separate_instance_variables
    sim, = run_source(<<~SRC)
      class Counter
        def initialize(n)
          @n = n
        end
        def value
          @n
        end
      end
      a = Counter.new(3)
      b = Counter.new(8)
      $DM0 = a.value + b.value * 100
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 803, dm0(sim), "a=3 b=8 にならない (共有されている)"
  end

  # 書き換えても混ざらない
  def test_writing_one_object_does_not_touch_the_other
    sim, = run_source(<<~SRC)
      class Counter
        def initialize(n)
          @n = n
        end
        def bump
          @n = @n + 1
        end
        def value
          @n
        end
      end
      a = Counter.new(1)
      b = Counter.new(1)
      a.bump
      a.bump
      $DM0 = a.value * 10 + b.value
    SRC

    assert_equal 31, dm0(sim), "a=3 b=1 にならない"
  end

  # 1 つのクラスで `@` が 2 つ以上
  def test_a_class_may_hold_several_instance_variables
    sim, = run_source(<<~SRC)
      class Point
        def initialize(x, y)
          @x = x
          @y = y
        end
        def sum
          @x + @y
        end
      end
      $DM0 = Point.new(3, 4).sum
    SRC

    assert_equal 7, dm0(sim)
  end

  # **トップレベルの `@` は変数のまま。** self は main 1 つなので今までどおり
  def test_a_top_level_instance_variable_stays_a_variable
    sim, codegen = run_source(<<~SRC)
      class Counter
        def initialize
          @n = 1
        end
        def value
          @n
        end
      end
      @top = 5
      $DM0 = Counter.new.value + @top
    SRC

    assert_equal 6, dm0(sim)
    assert_equal 1, codegen.general_global_count, "@top のぶんだけ枠を使う"
  end

  # クラスのメソッドの `@` は枠を使わない
  def test_class_instance_variables_take_no_global_slot
    _sim, codegen = run_source(<<~SRC)
      class Point
        def initialize(x, y)
          @x = x
          @y = y
        end
        def sum
          @x + @y
        end
      end
      $DM0 = Point.new(1, 2).sum
    SRC

    assert_equal 0, codegen.general_global_count, "@x @y が枠を取ってしまっている"
  end
  # --- 生成物とシミュレータが食い違わないこと ---
  #
  # **実機で ERROR=3 が出て気づきました。** シミュレータには
  # 「オブジェクトなら見出しのクラス番号を読む」枝があるのに、生成器には
  # 入っていませんでした。クラスのテストは全部シミュレータで走るので、
  # 874 件が通ったまま実機だけが落ちました。
  #
  # **型の枝は生成物の側でも見ます。** 片方だけ直すと同じことが起きます。

  def test_the_generated_lookup_reads_the_class_from_an_object
    FaRuby::Dialect.all.each do |dialect|
      source = FaRuby::KvsGenerator.new(dialect: dialect).source
      row = source[/探索の行.*?\n(?:.*\n){0,12}/m]

      refute_nil row, "#{dialect.model}: 探索の行が見つからない"
      # **番号では見ません。** タグ 10 は 1 命令 10 ワードのフレームにも
      # 出てくるので、`"10"` を探すと枝が無くても当たってしまいます
      # (このテストを書いたとき実際に空振りしました)
      assert_includes row, "オブジェクトは見出しのクラス番号",
                      "#{dialect.model}: **オブジェクトの枝が無い** " \
                      "(a.value が main の行を引いて ERROR=3 になる)"
    end
  end

  # **レシーバのアドレスを枝に入る前に載せていること**
  #
  # 枝が有るだけでは足りません。KV はアドレスを Z に組み立ててから指すので、
  # 載せる行が組み込みの枝の中にあると、ユーザー定義の枝ではその行を通らず、
  # Z に残っていたバイトコードのアドレスをタグとして読みます。**クラスでも
  # オブジェクトでもないと見えるので 0 行目 (main) に落ち、名前が重なって
  # いなければ ERROR=3、重なっていれば黙って main の方を呼びます。**
  #
  # KV-5000 の実機でこうなっていました。三菱は添字で直に指すので出ません。
  def test_the_receiver_address_is_loaded_before_the_builtin_split
    %w[KV-5000 KV-X500].each do |model|
      source = FaRuby::KvsGenerator.new(dialect: FaRuby::Dialect.for(model)).source
      before = source[/ユーザー定義メソッドID.*?組み込みメソッド。フレームを積まず/m]

      refute_nil before, "#{model}: OP_SEND の振り分けが見つからない"
      assert_match(/^\s*Z1 :?= .*#{FaRuby::VmConstants::SLOT_WORDS}/, before,
                   "#{model}: **レシーバのアドレスが枝の中で載っている**。" \
                   "ユーザー定義の枝はその行を通らない")
    end
  end

  # 上を一般に防ぐ仕掛け。枝をまたいで Z を使い回そうとしたら生成で止まる
  def test_an_address_taken_in_one_branch_cannot_be_used_in_another
    emitter = FaRuby::KvsEmitter.new(layout: layout, dialect: FaRuby::Dialect.for("KV-5000"))
    emitter.begin_instruction

    error = assert_raises(FaRuby::GeneratorError) do
      emitter.if_("Z5 = 1") { emitter.send(:reg_slot, :a) }
      emitter.if_("Z5 = 2") { emitter.send(:reg_slot, :a) }
    end

    assert_includes error.message, "別の枝"
  end

  # 同じ流れの中なら使い回せる (行は 1 回しか出ない)
  def test_an_address_taken_before_a_branch_is_reused_inside_it
    emitter = FaRuby::KvsEmitter.new(layout: layout, dialect: FaRuby::Dialect.for("KV-5000"))
    emitter.begin_instruction
    emitter.send(:reg_slot, :a)
    emitter.if_("Z5 = 1") { emitter.send(:reg_slot, :a) }

    assert_equal 1, emitter.lines.count { |l| l.match?(/^\s*Z1 = /) },
                 "アドレスを載せる行が 1 回で済んでいない"
  end

  # `new` が確保したオブジェクトの見出しにクラス番号を書くこと
  def test_the_generated_new_writes_the_class_number
    FaRuby::Dialect.all.each do |dialect|
      source = FaRuby::KvsGenerator.new(dialect: dialect).source

      assert_includes source, "クラス番号", "#{dialect.model}: 見出しに書いていない"
    end
  end
  # --- クラスメソッド ---

  # **`def self.limit` は特異クラスの行に入ります。** `Counter#limit` と
  # `Counter.limit` は別のメソッドなので、同じ行には置けません
  def test_a_class_method_lands_in_the_singleton_row
    sim, codegen = run_source(<<~SRC)
      class Counter
        def self.limit
          5
        end
      end
    SRC

    number = codegen.class_numbers.fetch("Counter")
    singleton = codegen.singleton_numbers.fetch(number)

    refute_equal number, singleton, "クラスと同じ行に入っている"
    assert_equal 1, row(sim, singleton).size, "特異クラスの行に入っていない"
    assert_empty row(sim, number), "インスタンスメソッドの行に入ってしまっている"
    assert_empty row(sim, CLASS_MAIN), "main の行に入ってしまっている"
  end

  def test_a_class_method_runs
    sim, = run_source(<<~SRC)
      class Counter
        def self.limit
          5
        end
      end
      $DM0 = Counter.limit
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 5, dm0(sim)
  end

  # `class << self` も同じところに行き着く
  def test_the_singleton_class_body_defines_the_same_thing
    sim, = run_source(<<~SRC)
      class Counter
        class << self
          def limit
            6
          end
        end
      end
      $DM0 = Counter.limit
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 6, dm0(sim)
  end

  # 引数も戻り値もふつうのメソッドと同じ
  def test_a_class_method_takes_arguments
    sim, = run_source(<<~SRC)
      class Calc
        def self.double(n)
          n * 2
        end
      end
      $DM0 = Calc.double(21)
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 42, dm0(sim)
  end

  # **クラスメソッドの中では self がクラスです。** だから隣のクラスメソッドを
  # レシーバ無しで呼べます
  def test_a_class_method_calls_another_one_on_self
    sim, = run_source(<<~SRC)
      class Counter
        def self.limit
          5
        end

        def self.twice
          limit + limit
        end
      end
      $DM0 = Counter.twice
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 10, dm0(sim)
  end

  # インスタンスメソッドの中からも呼べる (レシーバはクラス名)
  def test_an_instance_method_calls_a_class_method
    sim, = run_source(<<~SRC)
      class Counter
        def self.limit
          5
        end

        def room
          Counter.limit - 1
        end
      end
      c = Counter.new
      $DM0 = c.room
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 4, dm0(sim)
  end

  # **インスタンスメソッドはクラスから呼べません。** 行が違うため
  def test_an_instance_method_is_not_reachable_on_the_class
    sim, = run_source(<<~SRC)
      class Counter
        def up
          1
        end
      end
      $DM0 = Counter.up
    SRC

    assert_equal VM_ERROR, sim.status, "エラーにならなかった"
    assert_equal FaRuby::OpcodeTable::UNKNOWN_METHOD_ERROR, error_of(sim),
                 "「そんなメソッドは無い」ではない"
  end

  # トップレベルの `def self.` は main の行。`foo` でも `self.foo` でも呼べる
  def test_a_top_level_class_method_lands_in_the_main_row
    sim, codegen = run_source(<<~SRC)
      def self.top_level
        9
      end
      $DM0 = top_level
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 9, dm0(sim)
    assert_equal 1, row(sim, CLASS_MAIN).size
    assert_empty codegen.singleton_numbers, "main に特異クラスの行を起こしている"
  end

  # クラス表 (固定領域) がクラス番号から特異クラスの行を指す
  def test_the_class_table_points_at_the_singleton_row
    codegen = FaRuby::PlcCodegen.new(compile(<<~SRC))
      class Counter
        def self.limit
          5
        end
      end
      class Other
        def up
          1
        end
      end
    SRC
    image = codegen.fixed_image
    counter = codegen.class_numbers.fetch("Counter")
    other = codegen.class_numbers.fetch("Other")

    assert_equal codegen.singleton_numbers.fetch(counter),
                 image[layout.class_table_addr(counter)]
    assert_equal CLASS_SINGLETON_NONE, image[layout.class_table_addr(other)],
                 "クラスメソッドが無いクラスに行を起こしている"
    assert_equal CLASS_SINGLETON_NONE, image[layout.class_table_addr(CLASS_MAIN)]
  end

  # **特異クラスも枠を使います。** クラスと同じ通し番号から取るため
  def test_singleton_rows_count_toward_the_class_limit
    bodies = (1...layout.max_classes).map { |i|
      "class C#{i}\n  def self.v\n    #{i}\n  end\nend\n"
    }.join
    irep = compile(bodies)

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(irep).validate!
    end

    assert_includes error.message, "クラスの数"
  end

  # **クラスメソッドの中では `@n` に置き場所がありません** (self がクラス)
  def test_instance_variables_in_a_class_method_stop_before_transfer
    irep = compile(<<~SRC)
      class Counter
        def self.remember
          @n = 1
        end
      end
    SRC

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(irep).validate!
    end

    assert_includes error.message, "@n"
  end
  # --- attr_accessor ---

  # **読み書きのメソッドはホストが合成します。** `OP_DEF` は出ません
  def test_attr_accessor_reads_and_writes
    sim, = run_source(<<~SRC)
      class Counter
        attr_accessor :n
      end
      c = Counter.new
      c.n = 7
      $DM0 = c.n
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 7, dm0(sim)
  end

  def test_attr_reader_only_reads
    sim, = run_source(<<~SRC)
      class Counter
        attr_reader :n

        def initialize
          @n = 5
        end
      end
      $DM0 = Counter.new.n
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 5, dm0(sim)
  end

  def test_attr_writer_only_writes
    sim, = run_source(<<~SRC)
      class Counter
        attr_writer :n

        def peek
          @n
        end
      end
      c = Counter.new
      c.n = 3
      $DM0 = c.peek
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 3, dm0(sim)
  end

  # 名前は 1 行に何個でも書ける
  def test_attr_accessor_takes_several_names
    sim, = run_source(<<~SRC)
      class Point
        attr_accessor :x, :y
      end
      p1 = Point.new
      p1.x = 1
      p1.y = 2
      $DM0 = p1.x + p1.y
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 3, dm0(sim)
  end

  # **オブジェクトごとに別の場所です** (`@n` と同じ仕組みなので当然ですが)
  def test_accessors_keep_objects_apart
    sim, = run_source(<<~SRC)
      class Cell
        attr_accessor :v
      end
      a = Cell.new
      b = Cell.new
      a.v = 4
      b.v = 9
      $DM0 = b.v - a.v
    SRC

    assert_equal VM_FINISHED, sim.status, "完了しなかった (error=#{error_of(sim)})"
    assert_equal 5, dm0(sim)
  end

  # **VM に足すものはありません。** 合成した irep は木の後ろに付く
  def test_accessors_are_synthesised_ireps
    codegen = FaRuby::PlcCodegen.new(compile(<<~SRC))
      class Counter
        attr_accessor :n
      end
      c = Counter.new
      c.n = 1
      $DM0 = c.n
    SRC
    entries = codegen.send(:irep_entries)
    synthesised = entries.select { |e| e[:accessor] }

    assert_equal 2, synthesised.size, "読み手と書き手の 2 つ"
    assert_equal %w[n n=], synthesised.map { |e| e[:accessor][:method] }
    assert_equal entries.size - 2, synthesised.first[:index], "木の後ろに付いていない"
    assert(synthesised.all? { |e| e[:irep].ilen == 9 }, "9 バイトではない")
  end

  # 呼ぶ側が無い名前は登録しない (メソッド表の枠を使わない)
  def test_the_method_table_holds_the_accessors
    codegen = FaRuby::PlcCodegen.new(compile(<<~SRC))
      class Counter
        attr_accessor :n
      end
      $DM0 = Counter.new.n
    SRC
    image = codegen.memory_image
    number = codegen.class_numbers.fetch("Counter")
    reader = codegen.send(:irep_entries).find { |e| e[:accessor]&.fetch(:method) == "n" }

    assert_equal reader[:index],
                 image[layout.method_table_addr(number, codegen.method_ids.fetch("n"))]
    refute codegen.method_ids.key?("n="), "呼んでいない書き手に ID を振っている"
  end

  # **`attr_accessor` の呼び出しは転送するバイト列で NOP に潰します**
  #
  # **irep は書き換えません。** 呼ぶ側と共有しているので、書き換えると
  # 同じ irep で 2 回 `PlcCodegen` を作ったときに 2 回目で見失います
  # (シミュレータが実際にそうします)。
  def test_the_attr_call_is_replaced_with_nops
    irep = compile(<<~SRC)
      class Counter
        attr_accessor :n
      end
      $DM0 = Counter.new.n
    SRC
    codegen = FaRuby::PlcCodegen.new(irep)
    image = codegen.fixed_image
    body = codegen.send(:irep_entries).find { |e| e[:irep].symbols.include?("attr_accessor") }
    transferred = (0...body[:irep].ilen).map { |i| image[body[:bytecode_base] + i] }

    send_at = FaRuby::Disassembler.new(body[:irep]).disassemble
                                  .find { |i| i[:name] == :OP_SSEND }[:offset]

    assert_includes body[:irep].instructions.bytes, 0x2D, "irep から呼び出しが消えている"
    refute_includes transferred, 0x2D, "転送するバイト列に呼び出しが残っている"
    assert_equal [0, 0, 0, 0], transferred[send_at, 4], "呼び出しの 4 バイトが NOP でない"
  end

  # 同じ irep で 2 回 codegen を作っても同じものが出る
  def test_accessors_survive_a_second_codegen
    irep = compile(<<~SRC)
      class Counter
        attr_accessor :n
      end
      $DM0 = Counter.new.n
    SRC
    first = FaRuby::PlcCodegen.new(irep)
    first.validate!
    second = FaRuby::PlcCodegen.new(irep)
    second.validate!

    assert_equal first.send(:accessors), second.send(:accessors)
  end

  # クラスメソッドの中では self がクラスなので置き場所が無い
  def test_attr_accessor_in_a_singleton_class_stops
    irep = compile(<<~SRC)
      class Counter
        class << self
          attr_accessor :n
        end
      end
    SRC

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(irep).validate!
    end

    assert_includes error.message, "attr_accessor"
  end

  # シンボル以外を渡したら転送前に止める
  def test_attr_accessor_needs_a_literal_symbol
    irep = compile(<<~SRC)
      class Counter
        name = :n
        attr_accessor name
      end
    SRC

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(irep).validate!
    end

    assert_includes error.message, "シンボル"
  end
end
