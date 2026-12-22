require "test_helper"

class LaunchersControllerTest < ActionDispatch::IntegrationTest
  test "動いているものは開くリンク、止まっているものは詳細へのリンク" do
    get root_path

    assert_response :success
    assert_select "a.launcher__link[href='https://pc.example.ts.net:43101/']", text: /買い物メモ/

    @units["shopping"]["ActiveState"] = "inactive"
    get root_path
    assert_select ".launcher__item--stopped a[href='#{app_path(apps(:shopping))}']"
  end

  test "tailnet で開いているときは同じホスト名を使う" do
    host! "home.other.ts.net:47101"
    get root_path

    assert_select "a[href='https://home.other.ts.net:43101/']"
  end

  test "隠したもの、追加の途中のもの、genkan 自身は出さない" do
    App.create!(name: "メモ", service: "notes", source_path: "/home/me/Work/notes", procedure: "standard")
    apps(:shopping).update!(hidden: true)
    get root_path

    assert_select ".launcher__item", 0
    assert_select ".empty-state"
  end

  test "manifest" do
    get pwa_manifest_path(format: :json)
    assert_equal "玄関", response.parsed_body["name"]
  end
end
