# systemd のユニットファイルの、失敗したときの扱いを調べる。
module UnitFileTestHelper
  extend ActiveSupport::Concern

  private
    # systemd は、コマンドの前の - で、そのコマンドが失敗してもサービスを続ける
    def assert_ignores_failure(unit, directive)
      line = unit[/^#{directive}=.*$/]
      assert line, "#{directive} がありません：#{unit}"
      assert line.start_with?("#{directive}=-"), "#{directive} が失敗すると、サービスが止まります：#{line}"
    end
end
