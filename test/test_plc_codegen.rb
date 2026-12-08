# frozen_string_literal: true

require "minitest/autorun"

require_relative "../tools/vm_constants"
require_relative "../tools/memory_layout"
require_relative "../tools/mrb_parser"
require_relative "../tools/plc_codegen"
require_relative "../simulator/em_memory"

# PlcCodegen のユニットテスト
# 値スロット (4ワード = 型タグ + 32ビット値 + 予備) のレイアウトを検証します。
class TestPlcCodegen < Minitest::Test
  include FaRuby::VmConstants

# テストは既定レイアウト (faruby_default.yml) を使う。
# 利用者の faruby.yml に影響されないようにするため。
def layout
  FaRuby::MemoryLayout.default
end

  # 合成 IREP を組み立てるヘルパー
  def build_irep(nregs: 3, nlocals: 2, pool: [], symbols: [], instructions: "\x69")
    irep = FaRuby::Irep.new
    irep.nregs = nregs
    irep.nlocals = nlocals
    irep.instructions = instructions
    irep.ilen = instructions.bytesize
    pool.each { |type, value| irep.add_pool_entry(FaRuby::PoolEntry.new(type, value)) }
    symbols.each { |s| irep.add_symbol(s) }
    irep
  end

  # 固定領域 (FM) のイメージを EmMemory にロードして返す
  #
  # 定数プールとシンボル表は固定領域にあるため fixed_image を見る
  def load_image(irep)
    image = FaRuby::PlcCodegen.new(irep).fixed_image
    em = FaRuby::EmMemory.new
    em.load_image(image)
    [em, image]
  end

  # 可変領域 (EM) のイメージ。レジスタや汎用グローバルの初期化を見る
  def mutable_image(irep) = FaRuby::PlcCodegen.new(irep).memory_image

  # === 定数プール ===

  def test_pool_slot_layout
    irep = build_irep(pool: [[:int32, 123456], [:int32, 7]])
    em, = load_image(irep)

    assert_equal TT_INTEGER, em.read_u16(layout.pool_type_addr(0))
    assert_equal 123456, em.read_s32(layout.pool_addr(0))
    assert_equal TT_INTEGER, em.read_u16(layout.pool_type_addr(1))
    assert_equal 7, em.read_s32(layout.pool_addr(1))
  end

  # 32ビット値がスロット境界をまたいで隣のエントリを壊さないこと
  def test_pool_slots_do_not_overlap
    irep = build_irep(pool: [[:int32, -1], [:int32, 42]])
    em, = load_image(irep)

    assert_equal(-1, em.read_s32(layout.pool_addr(0)))
    assert_equal 42, em.read_s32(layout.pool_addr(1))
    assert_equal TT_INTEGER, em.read_u16(layout.pool_type_addr(1))
  end

  def test_pool_stride_is_slot_words
    assert_equal SLOT_WORDS,
                 layout.pool_slot_addr(1) - layout.pool_slot_addr(0)
    assert_equal layout.pool_slot_addr(0) + SLOT_VALUE_OFFSET,
                 layout.pool_addr(0)
  end

  # int64 は下位32ビットのみ使用する (従来の挙動を維持)
  def test_pool_int64_truncated_to_32bit
    irep = build_irep(pool: [[:int64, 0x1_0000_0007]])
    em, = load_image(irep)

    assert_equal TT_INTEGER, em.read_u16(layout.pool_type_addr(0))
    assert_equal 7, em.read_s32(layout.pool_addr(0))
  end

  # 実数は IEEE754 単精度のビット列として格納する
  # (PLC 側は値ワードを .F で読む)
  def test_pool_float_is_stored_as_ieee754
    irep = build_irep(pool: [[:float, 1.5]])
    em, = load_image(irep)

    assert_equal TT_FLOAT, em.read_u16(layout.pool_type_addr(0))
    assert_equal 0x3FC00000, em.read_u32(layout.pool_addr(0))
  end

  # 対応していない型はスロットを 0 (TT_EMPTY) で埋める
  #
  # OP_LOADL はタグごと複製するため、書かずに残すと不定のタグを拾う。
  # TT_EMPTY なら少なくとも偽として扱われ、挙動が決まる。
  def test_unsupported_pool_entry_is_zeroed
    irep = build_irep(pool: [[:bigint, { sign: 0, digits: "\x01" }]])
    em, image = load_image(irep)

    assert image.key?(layout.pool_type_addr(0)), "タグを書かずに残さない"
    assert_equal TT_EMPTY, em.read_u16(layout.pool_type_addr(0))
    assert_equal 0, em.read_s32(layout.pool_addr(0))
  end

  # === 文字列定数 ===
  #
  # 値スロットには入らないので、FM の文字列領域に置いて位置と長さだけを持つ

  def codegen(irep, **opts) = FaRuby::PlcCodegen.new(irep, **opts)

  def test_a_string_pool_entry_holds_its_position_and_length
    irep = build_irep(pool: [[:string, "hi"]])
    em, = load_image(irep)

    assert_equal TT_STRING, em.read_u16(layout.pool_type_addr(0))
    assert_equal 0, em.read_u16(layout.pool_addr(0)), "文字列領域の先頭からの位置"
    assert_equal 2, em.read_u16(layout.pool_addr(0) + 1), "バイト数"
  end

  # 1 ワードに 2 バイト、先の文字が上位。KV-5000 の文字列デバイスと同じ並び
  def test_string_bytes_pack_two_to_a_word_with_the_first_byte_high
    irep = build_irep(pool: [[:string, "ABCDE "]])
    em, = load_image(irep)

    assert_equal 0x4142, em.read_u16(layout.string_addr(0))
    assert_equal 0x4344, em.read_u16(layout.string_addr(1))
    assert_equal 0x4520, em.read_u16(layout.string_addr(2))
  end

  # 奇数バイトなら最後のワードの下位バイトは 0。デバイスへ書けば終端になる
  def test_an_odd_length_string_pads_the_last_word_with_zero
    irep = build_irep(pool: [[:string, "abc"]])
    em, = load_image(irep)

    assert_equal 0x6162, em.read_u16(layout.string_addr(0))
    assert_equal 0x6300, em.read_u16(layout.string_addr(1))
  end

  # OP_STRING は毎回複製するので、元を共有しても Ruby の意味は変わらない
  def test_the_same_bytes_share_one_constant
    irep = build_irep(pool: [[:string, "hi"], [:string, "hi"]])
    em, = load_image(irep)

    assert_equal em.read_u16(layout.pool_addr(0)), em.read_u16(layout.pool_addr(1))
    assert_equal 1, codegen(irep).string_constants.size
  end

  def test_different_strings_take_different_positions
    irep = build_irep(pool: [[:string, "hi"], [:string, "yo"]])
    em, = load_image(irep)

    assert_equal 0, em.read_u16(layout.pool_addr(0))
    assert_equal 1, em.read_u16(layout.pool_addr(1))
  end

  # 1 スロットに収まらない文字列は転送前に止める
  def test_a_string_longer_than_a_slot_stops_the_build
    long = "a" * (layout.max_string_bytes + 1)
    irep = build_irep(pool: [[:string, long]])

    assert_raises(FaRuby::CodegenError) { codegen(irep).fixed_image }
  end

  # === 文字コード ===
  #
  # バイト列は変換しない。種別だけを VM 状態に置き、文字数を数えるのに使う

  def test_the_encoding_defaults_to_utf8
    irep = build_irep
    em = FaRuby::EmMemory.new
    em.load_image(mutable_image(irep))

    assert_equal ENCODING_UTF8, em.read_u16(layout.str_encoding_addr)
  end

  def test_the_encoding_is_written_to_vm_state
    irep = build_irep
    em = FaRuby::EmMemory.new
    em.load_image(codegen(irep, encoding: ENCODING_SJIS).memory_image)

    assert_equal ENCODING_SJIS, em.read_u16(layout.str_encoding_addr)
  end

  # mrbc はマジックコメントを見ないので、読むのは faRuby の仕事
  def test_reading_the_magic_comment
    detect = ->(s) { FaRuby::PlcCodegen.detect_encoding(s) }

    assert_equal ENCODING_UTF8, detect.call("x = 1\n")
    assert_equal ENCODING_UTF8, detect.call("# encoding: utf-8\nx = 1\n")
    assert_equal ENCODING_SJIS, detect.call("# encoding: shift_jis\n")
    assert_equal ENCODING_SJIS, detect.call("# coding: windows-31j\n")
    assert_equal ENCODING_SJIS, detect.call("#!/usr/bin/env ruby\n# coding: cp932\n")
    assert_equal ENCODING_ASCII, detect.call("# encoding: ascii\n")
  end

  def test_an_unsupported_encoding_stops_the_build
    assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.detect_encoding("# encoding: euc-jp\n")
    end
  end

  # === 設定定数 ===

  def test_a_setting_constant_gets_its_own_symbol_kind
    irep = build_irep(symbols: ["FARUBY_STR_FILL"])
    em, = load_image(irep)

    assert_equal SYMBOL_KIND_SETTING,
                 em.read_u16(layout.device_table_addr(0) + DEVICE_TABLE_KIND_OFFSET)
    assert_equal SETTING_STR_FILL, em.read_u16(layout.device_table_addr(0))
  end

  # 接頭辞で始まって表に無い名前は書き間違い。実行してから気づくより早く止める
  def test_an_unknown_faruby_constant_stops_the_build
    irep = build_irep(symbols: ["FARUBY_NOPE"])

    assert_raises(FaRuby::CodegenError) { load_image(irep) }
  end

  # 接頭辞で始まらない定数は利用者のもの。メソッド名と同じ扱いで放っておく
  def test_an_ordinary_constant_is_left_alone
    irep = build_irep(symbols: ["MY_LIMIT"])
    em, = load_image(irep)

    assert_equal SYMBOL_KIND_METHOD,
                 em.read_u16(layout.device_table_addr(0) + DEVICE_TABLE_KIND_OFFSET)
  end

  # === 文字列を書くデバイス ===

  def test_a_plain_device_keeps_its_width
    assert_equal ACCESS_S, FaRuby::PlcCodegen.parse_device_name("DM100")[:access_type]
    assert_equal ACCESS_L, FaRuby::PlcCodegen.parse_device_name("DM100L")[:access_type]
  end

  # 長さは同じワードに詰める。既存の幅は 0-5 なので 6 以上なら文字列
  def test_the_string_suffix_packs_its_length
    assert_equal ACCESS_STR, FaRuby::PlcCodegen.parse_device_name("DM100T")[:access_type]
    assert_equal ACCESS_STR + 6 * ACCESS_STR_LENGTH_SCALE,
                 FaRuby::PlcCodegen.parse_device_name("DM100T6")[:access_type]
  end

  # 16進アドレスの B でも T は16進数字ではないので曖昧にならない
  def test_the_string_suffix_on_a_hex_address
    assert_nil FaRuby::PlcCodegen.parse_device_name("B1F")[:access_type],
               "$B1F は 0x1F の個別ビット"
  end

  # === 16 進アドレスと幅サフィックス ===
  #
  # B は 16 進アドレスなので A-F はアドレスの一部になる。幅を付けたいときは
  # `_` で区切る。**ビットデバイスにも幅は付けられる** (連続したビット列)

  def test_a_hex_digit_belongs_to_the_address
    %w[B1F B1D B1A].each do |name|
      parsed = FaRuby::PlcCodegen.parse_device_name(name)

      assert_nil parsed[:access_type], "#{name} は個別ビット"
      assert parsed[:bit], name
    end
    assert_equal 0x1F, FaRuby::PlcCodegen.parse_device_name("B1F")[:z_offset]
  end

  # 区切ればアドレスと幅に分かれる
  def test_an_underscore_separates_the_width
    parsed = FaRuby::PlcCodegen.parse_device_name("B1_F")

    assert_equal 1, parsed[:z_offset]
    assert_equal ACCESS_F, parsed[:access_type]
  end

  # 16 進数字でない文字なら区切らなくてもよい
  def test_a_non_hex_letter_reads_as_a_width
    parsed = FaRuby::PlcCodegen.parse_device_name("B1L")

    assert_equal 1, parsed[:z_offset]
    assert_equal ACCESS_L, parsed[:access_type]
  end

  # 10 進アドレスのデバイスにこの曖昧さは無い
  def test_a_decimal_address_has_no_ambiguity
    parsed = FaRuby::PlcCodegen.parse_device_name("R1F")

    assert_equal 1, parsed[:z_offset]
    assert_equal ACCESS_F, parsed[:access_type]
  end
  # ビットデバイスに文字列を書いても表示器から読めない
  def test_a_string_on_a_bit_device_stops_the_build
    assert_raises(FaRuby::CodegenError) { FaRuby::PlcCodegen.parse_device_name("MR100T6") }
  end

  # プール領域がデバイスマッピングテーブル (EM5000) を侵さないこと
  def test_pool_region_fits_before_device_table
    last = layout.pool_slot_addr(layout.max_pool - 1) + SLOT_WORDS - 1
    assert_operator last, :<, layout.device_table_base
  end

  # === 領域あふれ検証 ===

  def test_validate_rejects_pool_overflow
    irep = build_irep(pool: Array.new(layout.max_pool + 1) { [:int32, 1] })
    err = assert_raises(FaRuby::CodegenError) { FaRuby::PlcCodegen.new(irep).fixed_image }
    assert_match(/定数プール/, err.message)
  end

  def test_validate_rejects_register_overflow
    irep = build_irep(nregs: layout.max_regs + 1)
    assert_raises(FaRuby::CodegenError) { FaRuby::PlcCodegen.new(irep).generate }
  end

  def test_validate_rejects_symbol_overflow
    irep = build_irep(symbols: Array.new(layout.max_symbols + 1) { |i| "$v#{i}" })
    assert_raises(FaRuby::CodegenError) { FaRuby::PlcCodegen.new(irep).fixed_image }
  end

  def test_validate_accepts_limits
    irep = build_irep(nregs: layout.max_regs, pool: Array.new(layout.max_pool) { [:int32, 1] })
    assert_equal FaRuby::PlcCodegen, FaRuby::PlcCodegen.new(irep).validate!.class
  end

  # === レジスタファイル ===

  def test_register_file_cleared_by_slot
    irep = build_irep(nregs: 3)
    image = mutable_image(irep)

    # R[0] はトップレベルの self なので 0 ではない (下のテストで見る)
    (1...3).each do |i|
      slot = layout.reg_slot_addr(i)
      SLOT_WORDS.times do |w|
        assert image.key?(slot + w), "EM#{slot + w} (R[#{i}] slot word #{w}) が初期化されていない"
        assert_equal 0, image[slot + w]
      end
    end
  end

  # **R[0] はトップレベルの self (main)。**
  #
  # mruby は `OP_LOADSELF` を書かずに R[0] が self である前提で呼び出す。
  # 空のままだとタグが TT_EMPTY で、レシーバが self の組み込みメソッド
  # (`loop`) が型検査で弾かれる。自分自身への呼び出しで渡されていくので、
  # ここを self にすればメソッドの中でも self のままになる
  def test_the_first_register_holds_the_top_level_self
    image = mutable_image(build_irep(nregs: 3))
    slot = layout.reg_slot_addr(0)

    assert_equal TT_OBJECT, image[slot + SLOT_TYPE_OFFSET]
    assert_equal TT_CANONICAL_VALUE.fetch(TT_OBJECT), image[slot + SLOT_VALUE_OFFSET]
  end

  # レジスタ領域が呼び出しスタックを侵さないこと
  def test_register_region_fits_before_the_call_stack
    last = layout.reg_slot_addr(layout.max_regs - 1) + SLOT_WORDS - 1
    assert_operator last, :<, layout.frame_stack_base
  end

  # === シンボル解析 (アクセス幅サフィックス) ===

  def assert_parsed(sym, device_type, address, access_type, bit)
    p = FaRuby::PlcCodegen.parse_device_symbol(sym)
    refute_nil p, "#{sym} が解析できない"
    assert_equal [device_type, address, access_type, bit],
                 [p[:device_type], p[:address], p[:access_type], p[:bit]], sym
  end

  def test_parse_word_device_suffixes
    assert_parsed("$DM100",  DEVICE_TYPE_DM, "100", ACCESS_S, false)  # 既定
    assert_parsed("$DM100S", DEVICE_TYPE_DM, "100", ACCESS_S, false)
    assert_parsed("$DM100U", DEVICE_TYPE_DM, "100", ACCESS_U, false)
    assert_parsed("$DM100L", DEVICE_TYPE_DM, "100", ACCESS_L, false)
    assert_parsed("$DM100D", DEVICE_TYPE_DM, "100", ACCESS_D, false)
    assert_parsed("$DM100F", DEVICE_TYPE_DM, "100", ACCESS_F, false)
    assert_parsed("$EM6000", DEVICE_TYPE_EM, "6000", ACCESS_S, false)
    assert_parsed("$ZF500L", DEVICE_TYPE_ZF, "500", ACCESS_L, false)
  end

  # ビットデバイスはサフィックスを取らない
  def test_parse_bit_devices
    assert_parsed("$MR10", DEVICE_TYPE_MR, "10", nil, true)
    assert_parsed("$R100", DEVICE_TYPE_R, "100", nil, true)
    assert_parsed("$T5",   DEVICE_TYPE_T, "5",   nil, true)
  end

  # $L100 (ラッチリレー) を $DM100L の L サフィックスと混同しないこと
  def test_parse_latch_relay_not_confused_with_long_suffix
    assert_parsed("$L100", DEVICE_TYPE_L, "100", nil, true)
  end

  # $B1F は16進アドレス。末尾 F を実数サフィックスと誤認しないこと
  def test_parse_hex_bit_device_not_confused_with_float_suffix
    assert_parsed("$B1F", DEVICE_TYPE_B, "1F", nil, true)
  end

  def test_parse_non_device_symbol
    assert_nil FaRuby::PlcCodegen.parse_device_symbol("$foo")
    assert_nil FaRuby::PlcCodegen.parse_device_symbol("$DM")
  end

  # dev コマンド用 ($ なし) も同じ解析をする
  def test_parse_device_name_bare
    p = FaRuby::PlcCodegen.parse_device_name("DM100L")
    assert_equal [DEVICE_TYPE_DM, "100", ACCESS_L, false],
                 [p[:device_type], p[:address], p[:access_type], p[:bit]]
  end

  # === アクセス幅のデバイステーブル出力 ===

  def test_device_table_stores_access_type
    irep = build_irep(symbols: ["$DM100", "$DM200L", "$MR10"])
    _em, image = load_image(irep)

    [[0, ACCESS_S], [1, ACCESS_L]].each do |idx, expected|
      addr = layout.device_table_base + idx * DEVICE_TABLE_STRIDE
      assert_equal expected, image[addr + 2], "シンボル #{idx} の access_type"
    end
    # サフィックス無しのビットデバイスは ACCESS_BIT。
    # 0 (ACCESS_S) と区別が要る。幅を付けると整数として扱われるため。
    assert_equal ACCESS_BIT, image[layout.device_table_base + 2 * DEVICE_TABLE_STRIDE + 2]
  end

  # ビットデバイスに幅を付けると整数として扱う
  # (MR 等はそのビットから連続したビット列、T / C は現在値)
  def test_bit_device_with_a_width_suffix_is_a_word_access
    irep = build_irep(symbols: ["$MR100", "$MR100L", "$MR100_L", "$T0D"])
    _em, image = load_image(irep)

    widths = (0..3).map { |i| image[layout.device_table_base + i * DEVICE_TABLE_STRIDE + 2] }
    assert_equal [ACCESS_BIT, ACCESS_L, ACCESS_L, ACCESS_D], widths
  end

  # B は16進アドレスなので D と F が数字と重なる。
  # アンダースコアで区切れば幅として読める。
  def test_hex_address_keeps_its_digits_unless_separated
    assert_equal 0x1F, FaRuby::PlcCodegen.parse_device_symbol("$B1F")[:z_offset]
    assert_nil FaRuby::PlcCodegen.parse_device_symbol("$B1F")[:access_type]

    separated = FaRuby::PlcCodegen.parse_device_symbol("$B1_F")
    assert_equal 0x1, separated[:z_offset]
    assert_equal ACCESS_F, separated[:access_type]
  end

  # KV が受け付ける略記 (E, D, M, L) は正式名に正規化する。
  # plc_access は略記を知らず、"L100" を受け付けても番号 100 を返して
  # LR100 (番号 16) と食い違うため、正規化しないと別のビットを読み書きする。
  ALIAS_PAIRS = {
    "$E100" => ["EM", DEVICE_TYPE_EM, 100],
    "$D100" => ["DM", DEVICE_TYPE_DM, 100],
    "$M100" => ["MR", DEVICE_TYPE_MR, 16],
    "$L100" => ["LR", DEVICE_TYPE_L,  16],
  }.freeze

  def test_shorthand_device_names_normalise_to_the_protocol_name
    ALIAS_PAIRS.each do |sym, (name, type, z_offset)|
      parsed = FaRuby::PlcCodegen.parse_device_symbol(sym)
      assert_equal name, parsed[:device_name], sym
      assert_equal type, parsed[:device_type], sym
      assert_equal z_offset, parsed[:z_offset], "#{sym} は #{name}100 と同じ番号"
    end
  end

  # 略記と正式名は同じものを指す
  def test_shorthand_matches_the_full_name
    { "$E100" => "$EM100", "$D100L" => "$DM100L",
      "$M100U" => "$MR100U", "$L100" => "$LR100" }.each do |short, full|
      assert_equal FaRuby::PlcCodegen.parse_device_symbol(full),
                   FaRuby::PlcCodegen.parse_device_symbol(short),
                   "#{short} と #{full}"
    end
  end

  def test_shorthand_device_families_normalise_too
    { "$L" => "LR", "$M" => "MR", "$D" => "DM", "$E" => "EM" }.each do |sym, name|
      assert_equal name, FaRuby::PlcCodegen.parse_device_family(sym)[:device_name], sym
    end
  end

  # 正式名を略記より先にマッチさせないと、LR100 が L + "R100"、
  # EM100 が E + "M100" になる
  def test_full_names_match_before_shorthands
    assert_equal 160, FaRuby::PlcCodegen.parse_device_symbol("$LR1000")[:z_offset]
    assert_equal DEVICE_TYPE_MR, FaRuby::PlcCodegen.parse_device_symbol("$MR100")[:device_type]
    assert_equal DEVICE_TYPE_EM, FaRuby::PlcCodegen.parse_device_symbol("$EM100")[:device_type]
    assert_equal DEVICE_TYPE_DM, FaRuby::PlcCodegen.parse_device_symbol("$DM100")[:device_type]
  end

  # $DML は DM + L。略記の D を先に取ると "ML" が幅として解釈できず壊れる
  def test_family_suffix_is_read_after_the_full_name
    assert_equal FaRuby::PlcCodegen.parse_device_family("$DL"),
                 FaRuby::PlcCodegen.parse_device_family("$DML")
  end

  # タイマ・カウンタは実数を扱えない (KV Studio の変換が通らない)
  def test_timer_and_counter_reject_float
    %w[$T0F $C0F $T0_F $T $C].each do |sym|
      next if %w[$T $C].include?(sym) # 幅無しは個別ビットなので対象外

      err = assert_raises(FaRuby::CodegenError, sym) { FaRuby::PlcCodegen.parse_device_symbol(sym) }
      assert_match(/実数/, err.message)
    end

    err = assert_raises(FaRuby::CodegenError) { FaRuby::PlcCodegen.parse_device_family("$TF") }
    assert_match(/実数/, err.message)
  end

  # 生成コードにも T / C の実数分岐を出さない
  def test_generated_code_has_no_float_branch_for_timers
    source = FaRuby::KvsGenerator.new.source
    refute_match(/\b[TC]0\.F:Z/, source)
    assert_match(/\bMR0\.F:Z/, source, "他のビットデバイスには残る")
  end

  # 10進アドレスのデバイスでは区切りが無くても曖昧にならない
  def test_decimal_address_needs_no_separator
    { "$T0D" => ACCESS_D, "$T0_D" => ACCESS_D, "$MR100L" => ACCESS_L,
      "$DM100_L" => ACCESS_L }.each do |sym, access|
      assert_equal access, FaRuby::PlcCodegen.parse_device_symbol(sym)[:access_type], sym
    end
  end

  # 汎用グローバルは Ruby の値を持つので常に32ビット
  def test_general_global_is_always_long
    irep = build_irep(symbols: ["$foo"])
    mappings = FaRuby::PlcCodegen.new(irep).device_mappings
    assert_equal ACCESS_L, mappings[0][:access_type]
  end

  # 実数デバイスはアクセス幅 F としてテーブルに載る
  def test_float_access_is_mapped
    irep = build_irep(symbols: ["$DM100F"])
    mappings = FaRuby::PlcCodegen.new(irep).device_mappings

    assert_equal ACCESS_F, mappings[0][:access_type]
    assert_equal DEVICE_TYPE_DM, mappings[0][:device_type]
    assert_equal "100", mappings[0][:address]
  end

  # シンボル表が固定ブロックの中に収まること
  #
  # **可変領域と比べても意味がありません。** 固定はバンクの先頭からの相対、
  # 可変は `base` からの絶対で、別の空間です (昔は 1 つのブロックでした)。
  def test_device_table_fits_in_the_fixed_block
    last = layout.device_table_base + layout.max_symbols * DEVICE_TABLE_STRIDE - 1

    assert_operator last, :<, layout.string_pool_base, "シンボル表の次は文字列定数"
    assert_operator layout.string_pool_base + layout.max_string_words, :<=,
                    layout.fixed_instance_size, "固定ブロックに収まる"
  end

  # === デバイスマッピング ===

  # === 時間 ===
  #
  # **読み出しに枝を足していません。** ticks は VM 状態の中の 2 ワードを
  # 普通のデバイス読みで、パルスは値スロットなので汎用グローバルの経路で
  # 読みます。どちらも `OP_GETGV` の振り分けに比較を増やしません。

  def test_ticks_is_a_plain_32bit_device_read
    mapping = FaRuby::PlcCodegen.new(build_irep(symbols: [TICKS_SYMBOL]))
                                .device_mappings.first

    assert_equal SYMBOL_KIND_VALUE, mapping[:kind]
    assert_equal ACCESS_L, mapping[:access_type], "32 ビット符号付き"
    assert_equal layout.ticks_addr, mapping[:z_offset]
    refute mapping[:general], "汎用グローバルの枠は使わない"
  end

  def test_every_clock_pulse_is_a_value_slot
    CLOCK_SYMBOLS.each do |period, sym|
      mapping = FaRuby::PlcCodegen.new(build_irep(symbols: [sym])).device_mappings.first

      assert_equal SYMBOL_KIND_GLOBAL, mapping[:kind], sym
      assert_equal layout.clock_slot_addr(period), mapping[:z_offset], sym
      refute mapping[:general], "#{sym} は汎用グローバルの枠を使わない"
    end
  end

  # 混ざっても汎用グローバルの採番は詰めて行われる
  def test_time_symbols_do_not_consume_general_global_slots
    symbols = [TICKS_SYMBOL, "$foo", *CLOCK_SYMBOLS.values]
    mappings = FaRuby::PlcCodegen.new(build_irep(symbols: symbols)).device_mappings
    foo = mappings.find { |m| m[:symbol] == "$foo" }

    assert_equal layout.general_global_slot_addr(0), foo[:z_offset]
  end

  # **`$FARUBY_` で始まる名前は予約。** 表に無いものは転送前に止める。
  # 通すと普通のグローバル変数になり、いつまでも 0 を返す変数ができるだけで
  # 書き間違いに気づけない
  def test_an_unknown_faruby_global_is_rejected
    irep = build_irep(symbols: ["$FARUBY_TIKS"])
    err = assert_raises(FaRuby::CodegenError) { FaRuby::PlcCodegen.new(irep).device_mappings }

    assert_match(/\$FARUBY_TIKS/, err.message)
    assert_match(/\$FARUBY_TICKS/, err.message, "正しい名前を挙げる")
  end

  # 予約の接頭辞が付かない名前は今までどおり通る
  def test_an_ordinary_global_is_untouched
    mapping = FaRuby::PlcCodegen.new(build_irep(symbols: ["$faruby_ticks"]))
                                .device_mappings.first

    assert mapping[:general]
  end

  def test_every_reserved_global_is_accepted
    RESERVED_GLOBALS.each do |sym|
      mapping = FaRuby::PlcCodegen.new(build_irep(symbols: [sym])).device_mappings.first

      refute mapping[:general], sym
    end
  end

  # 置き場所は VM 状態の中。**レジスタ領域を侵さない**
  def test_the_time_area_fits_inside_the_vm_state
    last = layout.clock_slot_addr(CLOCK_SYMBOLS.keys.max) + SLOT_WORDS - 1

    assert_operator layout.ticks_addr, :>=, layout.vm_state_base
    assert_operator last, :<, layout.reg_file_base
  end

  def test_device_mappings_general_globals
    irep = build_irep(symbols: ["$foo", "$bar"])
    mappings = FaRuby::PlcCodegen.new(irep).device_mappings

    assert_equal [true, true], mappings.map { |m| m[:general] }
    assert_equal layout.general_global_slot_addr(0), mappings[0][:z_offset]
    assert_equal layout.general_global_slot_addr(1), mappings[1][:z_offset]
    # 値スロットの先頭。VM が型タグごと写す
    assert_equal layout.general_global_base, mappings[0][:z_offset]
    assert_equal SYMBOL_KIND_GLOBAL, mappings[0][:kind]
  end

  # === インスタンス変数 ===

  # **`@foo` は汎用グローバルと同じ値スロットに置く。**
  #
  # self が 1 つしか無いので名前ごとに 1 枠で足ります (doc/instance_vars.md)。
  # VM から見ると `$foo` と区別がありません。
  def test_an_instance_variable_takes_a_general_global_slot
    irep = build_irep(symbols: ["@count"])
    mapping = FaRuby::PlcCodegen.new(irep).device_mappings.first

    assert mapping[:general], "汎用グローバルの枠に入っていない"
    assert_equal SYMBOL_KIND_GLOBAL, mapping[:kind]
    assert_equal layout.general_global_slot_addr(0), mapping[:z_offset]
  end

  # `$foo` と `@foo` は別の枠。名前が違うので別のもの
  def test_a_dollar_and_an_at_sign_are_different_variables
    irep = build_irep(symbols: ["$n", "@n"])
    mappings = FaRuby::PlcCodegen.new(irep).device_mappings

    refute_equal mappings[0][:z_offset], mappings[1][:z_offset]
  end

  # **クラス変数は転送前に止める。**
  #
  # `@` で始まるので振り分けを素通りしてしまい、命令 (`OP_SETCV`) が無いまま
  # シンボルだけが枠を取ります。Ruby もトップレベルの `@@` を許していません
  def test_a_class_variable_stops
    irep = build_irep(symbols: ["@@count"])
    error = assert_raises(FaRuby::CodegenError) { FaRuby::PlcCodegen.new(irep).device_mappings }

    assert_includes error.message, "@@count"
    assert_includes error.message, "@count"
  end

  # === 変数の数 ===

  # **枠を超えたら止める。** 溢れると次に並ぶ配列プールに重なり、
  # 配列を壊しながら動くので気づきにくい
  #
  # **変数はシンボルも 1 つ使うので、どちらが先に効くかは配置で決まります。**
  # 既定はどちらも同じ数なので、シンボル数に余裕を持たせた配置で見ます
  def small(globals)
    FaRuby::MemoryLayout.from_config("max_globals" => globals,
                                     "max_symbols" => globals * 2)
  end

  def test_too_many_variables_stops
    layout = small(20)
    names = (1..layout.max_globals).map { |i| "$v#{i}" }
    FaRuby::PlcCodegen.new(build_irep(symbols: names), layout: layout).validate!

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(build_irep(symbols: names + ["$over"]), layout: layout).validate!
    end

    assert_includes error.message, "変数の数"
  end

  # `$foo` と `@foo` は同じ枠を分け合う
  def test_globals_and_instance_variables_share_the_limit
    layout = small(20)
    names = (1..layout.max_globals).map { |i| "@v#{i}" }

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(build_irep(symbols: names + ["$over"]), layout: layout).validate!
    end

    assert_includes error.message, "変数の数"
  end

  # === 名前の数 ===

  # **1 つの irep が 256 を超えても通る。** `OP_EXT2` を実装したので
  #
  # mruby は 256 個目の名前から `OP_EXT2` を置いてオペランドを 2 バイトに
  # します。VM が旗を見て読むようにしたため、**残る上限はシンボル表の
  # 大きさだけ**です。
  def test_one_irep_may_hold_more_than_256_names
    roomy = FaRuby::MemoryLayout.from_config("max_symbols" => 1000,
                                             "max_globals" => 1000,
                                             "max_bytecode" => 20_000)
    names = (1..300).map { |i| "$v#{i}" }

    FaRuby::PlcCodegen.new(build_irep(symbols: names), layout: roomy).validate!
  end

  # 表に入らなければ止める
  def test_more_names_than_the_table_stops
    roomy = FaRuby::MemoryLayout.from_config("max_symbols" => 300,
                                             "max_globals" => 1000,
                                             "max_bytecode" => 20_000)
    names = (1..301).map { |i| "$v#{i}" }

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(build_irep(symbols: names), layout: roomy).validate!
    end

    assert_includes error.message, "シンボル数"
  end

  # === 定義されていないメソッド ===
  #
  # 綴り間違いは実行してみるまで分からなかった (ERROR=3)。転送前に止める

  # OP_SSEND a b c (self へのメソッド呼び出し)
  def send_self(sym_index) = [45, 1, sym_index, 0].pack("C*")

  # OP_DEF a b (メソッド表への登録)
  def define_method_op(sym_index) = [95, 1, sym_index].pack("C*")

  def test_calling_a_method_that_is_never_defined_stops
    irep = build_irep(symbols: %w[write_outputs],
                      instructions: send_self(0) + "\x69")

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(irep).validate!
    end

    assert_includes error.message, "write_outputs"
    assert_includes error.message, "ERROR=3"
  end

  # **`require` は mrbc を通ってしまいます。** 「`def` がどこにもありません」
  # では何を直せばよいか分からないので、分け方を案内して止めます
  def test_require_points_at_the_library_line
    %w[require require_relative load].each do |name|
      irep = build_irep(symbols: [name], instructions: send_self(0) + "\x69")

      error = assert_raises(FaRuby::CodegenError) do
        FaRuby::PlcCodegen.new(irep).validate!
      end

      assert_includes error.message, "#{name} は使えません"
      assert_includes error.message, "`# library:` 行"
    end
  end

  # 同じ名前に def があれば通る
  def test_a_defined_method_passes
    irep = build_irep(symbols: %w[write_outputs],
                      instructions: define_method_op(0) + send_self(0) + "\x69")

    FaRuby::PlcCodegen.new(irep).validate!
  end

  # **def は別の irep にあってもよい。** メソッドの中で呼ぶ形がこれ
  def test_the_definition_may_live_in_another_irep
    child = build_irep(symbols: %w[helper], instructions: send_self(0) + "\x69")
    parent = build_irep(symbols: %w[helper],
                        instructions: define_method_op(0) + "\x69")
    parent.add_child(child)

    FaRuby::PlcCodegen.new(parent).validate!
  end

  # 組み込みメソッドは def が要らない
  def test_builtin_methods_need_no_definition
    irep = build_irep(symbols: %w[length], instructions: send_self(0) + "\x69")

    FaRuby::PlcCodegen.new(irep).validate!
  end

  # **オペランド b を名前として読むのは呼び出しと def だけ。** ほかの命令では
  # 飛び先や即値が入っていて、シンボル表を引くと別の名前に当たる
  def test_other_opcodes_are_not_read_as_method_names
    # OP_LOADI a b。b = 0 だが名前ではない
    irep = build_irep(symbols: %w[never_defined], instructions: [3, 1, 0].pack("C*") + "\x69")

    FaRuby::PlcCodegen.new(irep).validate!
  end

  # === 代入されていない変数 ===

  # OP_GETGV a b / OP_SETGV a b
  def read_var(sym_index)  = [21, 1, sym_index].pack("C*")
  def write_var(sym_index) = [22, 1, sym_index].pack("C*")

  # OP_GETIV a b / OP_SETIV a b (`@foo`。同じ枠を使う)
  def read_ivar(sym_index)  = [25, 1, sym_index].pack("C*")
  def write_ivar(sym_index) = [26, 1, sym_index].pack("C*")

  def test_reading_a_variable_that_is_never_assigned_stops
    irep = build_irep(symbols: %w[@conv_out], instructions: read_ivar(0) + "\x69")

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(irep).validate!
    end

    assert_includes error.message, "@conv_out"
    assert_includes error.message, "nil"
  end

  def test_a_variable_that_is_assigned_passes
    irep = build_irep(symbols: %w[@conv_out],
                      instructions: write_ivar(0) + read_ivar(0) + "\x69")

    FaRuby::PlcCodegen.new(irep).validate!
  end

  # **`@foo` と `$foo` は同じ枠。** 代入が別の irep にあってもよい
  def test_the_assignment_may_live_in_another_irep
    child = build_irep(symbols: %w[$flag], instructions: read_var(0) + "\x69")
    parent = build_irep(symbols: %w[$flag], instructions: write_var(0) + "\x69")
    parent.add_child(child)

    FaRuby::PlcCodegen.new(parent).validate!
  end

  # **デバイスは読むだけで正しい。** 入力はラダーが書く
  def test_devices_may_be_read_only
    irep = build_irep(symbols: %w[$DM100], instructions: read_var(0) + "\x69")

    FaRuby::PlcCodegen.new(irep).validate!
  end

  # faRuby が用意する名前も読むだけ
  def test_faruby_names_may_be_read_only
    irep = build_irep(symbols: %w[$FARUBY_TICKS], instructions: read_var(0) + "\x69")

    FaRuby::PlcCodegen.new(irep).validate!
  end

  # **シンボル表は全 irep が分け合う 1 本です。** メソッドに分けても増えません
  def test_the_symbol_table_is_shared_by_every_irep
    roomy = FaRuby::MemoryLayout.from_config("max_symbols" => 300,
                                             "max_globals" => 1000,
                                             "max_bytecode" => 20_000)
    irep = build_irep(symbols: (1..200).map { |i| "$a#{i}" })
    irep.add_child(build_irep(symbols: (1..200).map { |i| "$b#{i}" }))

    error = assert_raises(FaRuby::CodegenError) do
      FaRuby::PlcCodegen.new(irep, layout: roomy).validate!
    end

    assert_includes error.message, "シンボル数", "合計 400 は 300 に入らない"
  end

  # 同じ名前は irep をまたいでも 1 枠。アドレスで数える
  def test_the_same_name_in_two_ireps_takes_one_slot
    irep = build_irep(symbols: ["@n"])
    irep.add_child(build_irep(symbols: ["@n"]))

    assert_equal 1, FaRuby::PlcCodegen.new(irep).general_global_count
  end

  # デバイス名付きシンボルは汎用領域を消費しない
  def test_device_mappings_mixed
    irep = build_irep(symbols: ["$DM100", "$foo", "$MR10", "$bar"])
    mappings = FaRuby::PlcCodegen.new(irep).device_mappings

    assert_equal [false, true, false, true], mappings.map { |m| m[:general] }
    assert_equal layout.general_global_slot_addr(0), mappings[1][:z_offset]
    assert_equal layout.general_global_slot_addr(1), mappings[3][:z_offset]
    assert_equal DEVICE_TYPE_DM, mappings[0][:device_type]
    assert_equal DEVICE_TYPE_MR, mappings[2][:device_type]
  end

  # 汎用グローバルのスロットは 0 初期化される
  def test_general_global_slots_cleared
    irep = build_irep(symbols: ["$foo"])
    image = mutable_image(irep)

    slot = layout.general_global_slot_addr(0)
    SLOT_WORDS.times do |w|
      assert image.key?(slot + w), "EM#{slot + w} が初期化されていない"
      assert_equal 0, image[slot + w]
    end
  end

  # デバイスマッピングテーブルには値スロットの先頭が入る
  def test_device_table_stores_the_slot_address
    irep = build_irep(symbols: ["$foo"])
    _em, image = load_image(irep)

    table_addr = layout.device_table_base
    assert_equal DEVICE_TYPE_EM, image[table_addr]
    assert_equal layout.general_global_slot_addr(0), image[table_addr + 1]
  end

  # === 生成される KV スクリプト ===

  def test_generate_emits_slot_addresses
    irep = build_irep(nregs: 2, pool: [[:int32, 99]])
    script = FaRuby::PlcCodegen.new(irep).generate

    # プールは固定領域に出力される。**バンクの先頭を足した絶対アドレス**
    assert_includes script, "#{layout.fixed_device(layout.pool_type_addr(0))} = #{TT_INTEGER}"
    assert_includes script, "#{layout.fixed_device_long(layout.pool_addr(0))} = 99"
    # レジスタクリアは 4 ワード/スロットの範囲を回る
    # 窓が呼び出しごとにずれるため、irep の nregs ではなく領域全体を回る
    assert_includes script,
                    "FOR Z1 = #{layout.reg_file_base} TO #{layout.reg_slot_addr(layout.max_regs) - 1}"
  end
end
