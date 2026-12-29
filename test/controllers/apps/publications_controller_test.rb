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
    assert_equal "公開されていません", shown_publication_status

    Tailnet.stubs(:ports).returns([ 43101 ])
    get app_path(@app)
    assert_equal "アプリ自身が公開", shown_publication_status
  end

  test "genkan が公開していることを示す" do
    path = work.join(".config/systemd/user/#{@app.service}.service.d/genkan.conf")
    path.dirname.mkpath
    path.write("")
    Tailnet.stubs(:ports).returns([ 43101 ])

    get app_path(@app)
    assert_equal "genkan が公開", shown_publication_status
  end

  test "停止中のアプリは、公開していると示さない" do
    standard = App.create!(name: "メモ", service: "notes", source_path: "/home/me/Work/notes", procedure: :standard, added_at: Time.current)

    get app_path(standard)
    assert_equal "停止中", shown_publication_status
  end

  test "genkan 自身には出さない" do
    get edit_app_path(apps(:genkan))
    assert_select "h2", text: "tailnet への公開", count: 0
  end

  private
    def shown_publication_status
      term = css_select("dt.facts__term").find { it.text.strip == "tailnet への公開" }
      term && term.next_element.text.strip
    end
end
