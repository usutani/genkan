require "test_helper"

class Apps::PublicationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Dir.stubs(:home).returns(work.to_s)
    @app = apps(:shopping)
  end

  test "genkan で公開し、やめる" do
    get edit_app_path(@app)
    assert_select "button", text: "genkan で公開する"

    post app_publication_path(@app)
    assert_redirected_to app_path(@app)
    assert_equal "公開しました", flash[:notice]

    get edit_app_path(@app)
    assert_select "button", text: "genkan での公開をやめる"

    delete app_publication_path(@app)
    assert_equal "公開解除しました", flash[:notice]
  end

  test "公開の状態を示す" do
    get app_path(@app)
    assert_select ".facts__value", text: "公開されていません"

    Tailnet.stubs(:ports).returns([ 43101 ])
    get app_path(@app)
    assert_select ".facts__value", text: "アプリ自身が公開"
  end

  test "genkan 自身には出さない" do
    get edit_app_path(apps(:genkan))
    assert_select "h2", text: "tailnet への公開", count: 0
  end
end
