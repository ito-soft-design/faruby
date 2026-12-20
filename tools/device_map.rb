# frozen_string_literal: true

require_relative "device_syntax"

module FaRuby
  # デバイスの割り付け表
  #
  # **割り付けは PLC ではなくプログラムのものです。** 同じ PLC に別の
  # プログラムを載せれば割り付けも変わるので、接続設定ではなくプログラムの
  # 隣に置き、プログラムの先頭 1 行でどの表を使うかを書きます。
  #
  #     # devices: line2.devices.rb
  #
  # 表は Ruby で書きます。**読むときに本当に実行します。** 連番の配線を
  # 手で並べずに済むのが値打ちで、16 点の入力を 1 行で書けます。
  #
  #     FaRuby.devices do
  #       map "start", "R0"
  #       16.times { |i| map "in_#{i}", "R#{100 + i}" }
  #     end
  #
  # 名前と割り付け先が正しいかはここでは見ません。**実デバイスと重なるかは
  # メーカーで違う**ので (三菱には X / Y がある)、機種が決まる
  # DeviceSyntax まで持っていってから検査します。
  class DeviceMap
    # プログラムの先頭に書く宣言
    DECLARATION = /\A#\s*devices:\s*(\S+)/

    # 名前 => 実デバイス
    attr_reader :mapping

    # 表のファイルのパス (宣言が無ければ nil)
    attr_reader :path

    def initialize(mapping = {}, warn_unmapped: false, path: nil)
      @mapping = mapping
      @warn_unmapped = warn_unmapped
      @path = path
    end

    # 表を通らずに実デバイスを直に書いた名前を知らせるか
    def warn_unmapped? = @warn_unmapped

    def size  = @mapping.size
    def empty? = @mapping.empty?

    def self.empty = @empty ||= new

    # プログラムから表を引く。宣言が無ければ空の表
    def self.for_program(source_path)
      name = declaration(File.read(source_path, encoding: "utf-8"))
      return empty unless name

      path = File.absolute_path?(name) ? name : File.join(File.dirname(source_path), name)
      unless File.file?(path)
        raise CodegenError,
              "割り付け表が見つかりません: #{path} " \
              "(#{File.basename(source_path)} の `# devices:` 行)"
      end

      load_file(path)
    end

    # `# devices:` 行を探す。無ければ nil
    #
    # **装置ごとの表を並べておき、`##` で無効にして切り替えられます。**
    # `#` の直後が `#` だと当たらないので、行を消さずに残せます。
    #
    #     # devices: line1.devices.rb      有効
    #     ## devices: line2.devices.rb     無効
    #
    # **有効な行が 2 本あったら止めます。** 先に書いた方を黙って使うと、
    # `##` の付け忘れに気づけません。
    def self.declaration(source)
      found = source.lines.filter_map { |line| line.match(DECLARATION)&.captures&.first }
      return nil if found.empty?
      return found.first if found.size == 1

      raise CodegenError,
            "`# devices:` 行が #{found.size} 本あります (#{found.join(', ')})。" \
            "使う 1 本だけを残し、ほかは `##` で無効にしてください"
    end

    # 表のファイルを実行して読む
    #
    # `load` を使うのは、同じファイルを読み直せるようにするためです
    # (`require` は 2 度目を黙って飛ばします)。
    def self.load_file(path)
      builder = Builder.new(path)
      previous = @collector
      @collector = builder
      begin
        Kernel.load(path)
      rescue CodegenError
        raise
      rescue SyntaxError, StandardError => e
        raise CodegenError, "割り付け表を読めません: #{path} (#{e.class}: #{e.message})"
      ensure
        @collector = previous
      end

      builder.to_device_map
    end

    # FaRuby.devices のブロックを受ける係
    def self.collect(&block)
      raise CodegenError, "FaRuby.devices にはブロックを渡してください" unless block
      unless @collector
        raise CodegenError,
              "FaRuby.devices は割り付け表のファイルの中だけで使えます " \
              "(プログラムの先頭に `# devices: ファイル名` と書いて指します)"
      end

      @collector.instance_eval(&block)
      nil
    end

    # 表を組み立てる係。`FaRuby.devices` のブロックの中の self
    #
    # **ブロックが 2 本あっても足し合わせます。** 入力と出力を別の
    # ブロックに分けて書けます。
    class Builder
      def initialize(path)
        @path = path
        @mapping = {}
        @warn_unmapped = false
      end

      # 抽象的な名前を実デバイスに割り付ける
      #
      # **配線は 1 点ずつ書きます。** 範囲を既定にしないのは、配線が連続して
      # いる保証が無いためです。並んでいるなら繰り返しで書けます。
      #
      # **words を渡すと連続した範囲になり、添字で引けます。**
      #
      #     map "iai_regs", "D100", 8    # $iai_regs[0] が D100、[7] が D107
      #
      # 数えるのはワードです (幅ではなく)。`$DM[i]` と同じ数え方にしてあり、
      # 添字はデバイス番号にそのまま足されます。
      def map(name, target, words = nil)
        name = name.to_s
        if @mapping.key?(name)
          raise CodegenError,
                "#{File.basename(@path)}: #{name} が 2 度出ています " \
                "(#{describe(@mapping[name])} と #{describe(target)})"
        end

        @mapping[name] = words.nil? ? target.to_s : [target.to_s, words]
      end

      # オブジェクトに渡せるデバイスを割り付ける
      #
      # **`map` は「中身」、`ref` は「デバイスそのもの」です。** `map` の名前を
      # 読むと ON/OFF や数値が返りますが、`ref` の名前は渡せる値 (ハンドル) に
      # なり、`@` に持たせられます。**インスタンス変数はオブジェクトごとに
      # 別**なので、同じクラスから作った 2 台が別のデバイスを叩きます。
      #
      #     ref "cyl1_mov_out", "Y2"      # 1 台目
      #     ref "cyl2_mov_out", "Y7"      # 2 台目。連番でなくてよい
      #
      #     @cyl1 = Cylinder.new($cyl1_mov_out)
      #     # クラスの中では @out[0] = true  (添字は参照を外す記号)
      #
      # 中身は `map` に幅 1 を渡したものと同じです。**連続した範囲は `map` の
      # 方で書きます** (`map "regs", "D100", 8`)。
      def ref(name, target)
        map(name, target, 1)
      end

      # 表を通らずに実デバイスを直に書いた名前を知らせる
      #
      # 全部を抽象化したい設備で `$R0` の直書きを見つけるためのものです。
      # 止めはしません。表は任意で、混ぜて使えるのが前提だからです。
      def warn_unmapped! = @warn_unmapped = true

      def to_device_map
        DeviceMap.new(@mapping, warn_unmapped: @warn_unmapped, path: @path)
      end

      private

      def describe(entry) = entry.is_a?(Array) ? entry.join(" x ") : entry.to_s
    end
  end

  # 割り付け表のファイルから呼ぶ入口
  def self.devices(&block) = DeviceMap.collect(&block)
end
