require "test_helper"

class PortTest < ActiveSupport::TestCase
  test "公開中、停止中のサービスのもの、待ち受け中のものを避ける" do
    create_live_source
    @units["notes"] = { "ActiveState" => "inactive", "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => "PORT=7202" }
    Port.stubs(:free?).with(7203).returns(false)

    assert_equal 7204, Port.next_available
  end
end
