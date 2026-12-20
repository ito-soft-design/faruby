# frozen_string_literal: true

require_relative "device_map"

module FaRuby
  # mrbc に渡すソースの並び
  #
  # **mruby に `require` はありません。** 書いてもコンパイルは通り、実行時に
  # `undefined method 'require'` で落ちます。代わりに `mrbc` は入力を複数
  # 受けると、1 つ目の終わりで次のファイルを字句解析器に継ぎ足します
  # (`mrbc.c` の `partial_hook`)。**出来上がる .mrb はソースを連結したものと
  # バイト単位で同じ**で、トップレベルは 1 本の irep に畳まれます。
  #
  # そこで、分けたファイルはプログラムの先頭で宣言します。
  #
  #     # library: counter.lib.rb
  #     # library: motor.lib.rb
  #
  # **並ぶ順は書いた順で、メインは最後です。** 連結と同じなので順は実行順に
  # なります — クラスを定義する前に使うと `uninitialized constant` です。
  #
  # **無いファイルを faRuby 側で止めるのが、このクラスの一番の仕事です。**
  # `mrbc` は開けないファイルを**警告だけで飛ばし、終了コードは 0 のまま
  # 残りのファイルで .mrb を作ります**。呼ぶ側は `system` の真偽しか見て
  # いないので、名前を打ち間違えると「定義の無いプログラムが黙って生成
  # される」形になります。だから渡す前に `File.file?` を見ます。
  #
  # 割り付け表 (DeviceMap) と同じ流儀です — 宣言はプログラムの先頭 1 行、
  # 相対名はそのプログラムのあるフォルダから引き、`##` で無効にできます。
  class SourceSet
    # プログラムの先頭に書く宣言
    #
    # **`##` を付ければ無効になります** (`#` の直後が `#` だと `\s*` が
    # 当たらない)。装置ごとのライブラリを並べて切り替えられます。
    DECLARATION = /\A#\s*library:\s*(\S+)/

    # mrbc に渡すパスの並び。宣言が無ければプログラム 1 本だけ
    #
    # **メインは最後です。** 定義が先、使う方が後になります。
    def self.for_program(source_path)
      names = declarations(File.read(source_path, encoding: "utf-8"))
      return [source_path] if names.empty?

      dir = File.dirname(source_path)
      seen = {}
      libraries = names.map do |name|
        path = File.absolute_path?(name) ? name : File.join(dir, name)
        check_found!(path, name, source_path)
        check_once!(path, name, source_path, seen)
        check_library!(path, source_path)
        path
      end

      libraries + [source_path]
    end

    # `# library:` 行を上から順に集める
    def self.declarations(source)
      source.lines.filter_map { |line| line.match(DECLARATION)&.captures&.first }
    end

    # **mrbc に渡す前に見ます。** mrbc は無いファイルを黙って飛ばします
    def self.check_found!(path, name, source_path)
      return if File.file?(path)

      raise CodegenError,
            "分けたファイルが見つかりません: #{path} " \
            "(#{File.basename(source_path)} の `# library:` 行の #{name})"
    end

    # 同じファイルを 2 回、またはメイン自身を並べていないか
    #
    # **2 回並べると中身が 2 回展開されます。** メソッドの再定義は Ruby では
    # 通ってしまうので、名前と irep の枠だけが黙って減ります
    def self.check_once!(path, name, source_path, seen)
      key = File.expand_path(path)

      if key == File.expand_path(source_path)
        raise CodegenError,
              "#{name} は #{File.basename(source_path)} 自身です。" \
              "`# library:` 行から外してください"
      end

      if seen.key?(key)
        raise CodegenError,
              "#{name} が `# library:` 行に 2 回あります " \
              "(#{File.basename(source_path)})。1 本だけ残してください"
      end

      seen[key] = name
    end

    # 分けたファイル側の宣言
    #
    # **どちらも黙って無視せずに止めます。** 書いたのに効いていない形が
    # 一番たちが悪いためです。入れ子を辿らないのは、並ぶ順を宣言から
    # そのまま読み取れるようにするためです
    def self.check_library!(path, source_path)
      source = File.read(path, encoding: "utf-8")

      nested = declarations(source)
      unless nested.empty?
        raise CodegenError,
              "#{File.basename(path)} が別のファイルを宣言しています " \
              "(#{nested.join(', ')})。**`# library:` 行は " \
              "#{File.basename(source_path)} にまとめて書いてください** — " \
              "入れ子は辿りません"
      end

      devices = source.lines.filter_map { |line| line.match(DeviceMap::DECLARATION)&.captures&.first }
      return if devices.empty?

      raise CodegenError,
            "#{File.basename(path)} に `# devices:` 行があります " \
            "(#{devices.join(', ')})。**割り付け表はメインのプログラム " \
            "(#{File.basename(source_path)}) にだけ書けます**"
    end
  end
end
