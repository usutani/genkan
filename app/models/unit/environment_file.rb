# ユニットの EnvironmentFile= で読み込むファイル。systemd と同じ書式で読む。
class Unit::EnvironmentFile
  # 値は、"…" か '…' をいくつでも並べ、そのあとに引用符なしの文字を続けたもの。すべてつなげて読む。
  # 行の終わりの \ は、次の行に続くことを表す。# や ; で始まる行は読み飛ばす
  QUOTED = /"(?:[^"\\]|\\.)*"|'[^']*'/m
  ASSIGNMENT = /^[ \t]*([A-Za-z_]\w*)[ \t]*=((?:[ \t]*(?:#{QUOTED}))*)[ \t]*((?:[^\\\n]|\\.)*)/m

  # systemctl show の「/path (ignore_errors=yes)」から作る
  def initialize(property)
    @path = property.sub(/ \(ignore_errors=(yes|no)\)\z/, "")
    @optional = property.end_with?("(ignore_errors=yes)")
  end

  # ユニットに書くときの形。頭の - は、ファイルがなくてもよいことを表す
  def to_s
    "#{"-" if @optional}#{@path}"
  end

  # 場所にはワイルドカードも使える。ないファイルは空とみなす
  def read
    Dir.glob(@path).map { parse File.read(it).scrub }.reduce({}, :merge)
  rescue SystemCallError
    {}
  end

  private
    def parse(content)
      content.scan(ASSIGNMENT).to_h do |name, quoted, plain|
        [ name, quoted.scan(QUOTED).map { unquote it }.join + plain.gsub(/\\(.)|\s+\z/m) { $1.to_s.delete("\r\n") } ]
      end
    end

    def unquote(quoted)
      if quoted.start_with?("'")
        quoted[1..-2]
      else
        quoted[1..-2].gsub(/\\(["\\$`\n])/) { $1.delete("\n") }
      end
    end
end
