require "test_helper"

class SupportTicketTest < ActionDispatch::IntegrationTest
  TOKEN = { access_token: "ACCESS" }.freeze
  STORED = { path_display: "/ticket.json" }.freeze

  setup do
    @user = create_user("Jane Roe")
    @admin = create_user("Admin", admin: true)
    @second_admin = create_user("Second", admin: true)
    @blocked_admin = create_user("Blocked", admin: true, blocked: true)
    @inventory = create_inventory(@user)
  end

  def uploaded(calls)
    JSON.parse(calls[1][1].body)
  end

  test "every page of a signed-in user has the help icon and the bottom link" do
    with_dropbox do
      get root_path
      assert_select "#help-link", 0
      assert_select "#ticket-link", 0

      sign_in @user
      [root_path, inventory_path(@inventory), user_path(@user), search_path(q: "x")].each do |path|
        get path
        assert_translated
        expected = new_support_ticket_path(link: "http://www.example.com#{path}", inventory_id: (@inventory.id if path == inventory_path(@inventory)))
        assert_select "#help-link[href=?]", expected
        assert_select "footer #ticket-link[href=?]", expected
      end
    end
  end

  test "the form shows what will be sent, in both languages" do
    sign_in @user
    with_dropbox do
      get new_support_ticket_path(link: inventory_url(@inventory), inventory_id: @inventory.id)
      assert_response :success
      assert_translated
      assert_select "#help-link", 0, "no link to the form on the form itself"
      assert_select "input[type=hidden][name=?][value=?]", "support_ticket[link]", inventory_url(@inventory)
      assert_select "input[type=hidden][name=?][value=?]", "support_ticket[inventory_id]", @inventory.id.to_s
      assert_select "select[name=?] option", "support_ticket[priority]", 3
      assert_select "select option[selected][value=?]", "Average"
      assert_select "#ticket-context dd", "Laptops"
      assert_select "#ticket-context dd", /Jane Roe/

      @user.update!(locale: "uz")
      get new_support_ticket_path
      assert_translated
      assert_select "h1", I18n.t("support.title", locale: :uz)
      assert_select "option[value=High]", I18n.t("support.priorities.high", locale: :uz)
    end
  end

  test "sending uploads a JSON file with all the fields" do
    sign_in @user
    with_dropbox([200, TOKEN], [200, STORED]) do |calls|
      post support_tickets_path, params: { support_ticket: { summary: "  Cannot add an item ", priority: "High",
                                                              link: inventory_url(@inventory), inventory_id: @inventory.id } }
      assert_redirected_to inventory_url(@inventory)
      assert_equal I18n.t("support.sent"), flash[:notice]

      argument = JSON.parse(calls[1][1]["Dropbox-API-Arg"])
      assert_match(%r{\A/ticket-\d{8}-\d{6}-\h{6}\.json\z}, argument["path"])

      data = uploaded(calls)
      assert_equal ["Reported by", "Inventory", "Link", "Priority", "Summary", "Admins", "Created at"], data.keys
      assert_equal "Jane Roe <#{@user.email}>", data["Reported by"]
      assert_equal "Laptops", data["Inventory"]
      assert_equal inventory_url(@inventory), data["Link"]
      assert_equal "High", data["Priority"]
      assert_equal "Cannot add an item", data["Summary"]
      assert_equal [@admin.email, @second_admin.email], data["Admins"], "blocked admins are left out"
      assert_match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/, data["Created at"])
    end
  end

  test "outside an inventory the field is empty and the folder setting is used" do
    sign_in @user
    with_dropbox([200, TOKEN], [200, STORED]) do |calls|
      ENV["DROPBOX_FOLDER"] = "/tickets/"
      post support_tickets_path, params: { support_ticket: { summary: "Question", priority: "Low", link: root_url } }
      assert_redirected_to root_url
      assert_nil uploaded(calls)["Inventory"]
      assert_match(%r{\A/tickets/ticket-}, JSON.parse(calls[1][1]["Dropbox-API-Arg"])["path"])
    end
  end

  test "a link to another site is replaced by the home page" do
    sign_in @user
    with_dropbox([200, TOKEN], [200, STORED]) do |calls|
      get new_support_ticket_path(link: "https://evil.example/phish")
      assert_select "input[name=?][value=?]", "support_ticket[link]", root_url

      post support_tickets_path, params: { support_ticket: { summary: "x", priority: "Low", link: "https://evil.example/phish" } }
      assert_redirected_to root_url
      assert_equal root_url, uploaded(calls)["Link"]
    end
  end

  test "invalid input is shown in the form and nothing is uploaded" do
    sign_in @user
    with_dropbox do |calls|
      post support_tickets_path, params: { support_ticket: { summary: " ", priority: "Urgent", link: inventory_url(@inventory) } }
      assert_response :unprocessable_entity
      assert_translated
      assert_select ".alert-danger li", 2
      assert_select "input[name=?][value=?]", "support_ticket[link]", inventory_url(@inventory)
      assert_empty calls
    end
  end

  test "an error from Dropbox is shown and the text is kept" do
    sign_in @user
    with_dropbox([400, { error: "invalid_grant", error_description: "refresh token is invalid or revoked" }]) do
      post support_tickets_path, params: { support_ticket: { summary: "Still here", priority: "High", link: root_url } }
      assert_response :bad_gateway
      assert_select ".alert-danger", /refresh token is invalid or revoked/
      assert_select "textarea", "Still here"
      assert_select "select option[selected][value=?]", "High"
    end
  end

  test "guests are sent to the sign-in page" do
    with_dropbox do |calls|
      get new_support_ticket_path
      assert_redirected_to new_user_session_path
      post support_tickets_path, params: { support_ticket: { summary: "x", priority: "Low" } }
      assert_redirected_to new_user_session_path
      assert_empty calls
    end
  end

  test "without the settings the links are hidden and the form is closed" do
    sign_in @user
    without_dropbox_settings do
      get root_path
      assert_select "#help-link", 0
      assert_select "#ticket-link", 0
      get new_support_ticket_path
      assert_redirected_to root_path
      assert_equal I18n.t("support.not_configured"), flash[:alert]
    end
  end
end
