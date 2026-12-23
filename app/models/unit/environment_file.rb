# ユニットの EnvironmentFile= で読み込むファイル。systemd と同じ書式で読む。
class Unit::EnvironmentFile
  # 値は "…"、'…'、引用符なしのどれか。# や ; で始まる行は読み飛ばす
  ASSIGNMENT = /^[ \t]*([A-Za-z_]\w*)[ \t]*=[ \t]*(?:"((?:[^"\\]|\\.)*)"|'([^']*)'|(.*))/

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
      content.scan(ASSIGNMENT).to_h do |name, double_quoted, single_quoted, plain|
        [ name, single_quoted || double_quoted&.gsub(/\\(["\\$`])/, '\1') || plain.rstrip.gsub(/\\(.)/, '\1') ]
      end
    end
end
