require "test_helper"

class ApiTokenTest < ActionDispatch::IntegrationTest
  setup do
    @owner = create_user("Owner")
    @writer = create_user("Writer")
    @admin = create_user("Admin", admin: true)
    @inventory = create_inventory(@owner)
    @inventory.inventory_accesses.create!(user: @writer)
  end

  test "the owner generates a token on the settings tab" do
    sign_in @owner
    get inventory_path(@inventory, tab: "settings")
    assert_translated
    assert_select "#api-access form[action=?]", api_token_inventory_path(@inventory)
    assert_select "#api-token", 0

    version = @inventory.lock_version
    post api_token_inventory_path(@inventory)
    assert_redirected_to inventory_path(@inventory, tab: "settings")
    token = @inventory.reload.api_token
    assert_match(/\A\h{48}\z/, token)
    assert_equal version, @inventory.lock_version, "an open settings page must keep auto-saving"

    follow_redirect!
    assert_translated
    assert_select "#api-token[readonly][value=?]", token
    assert_select "#api-access button[data-confirm]"
  end

  test "a new token replaces the old one" do
    sign_in @admin
    post api_token_inventory_path(@inventory)
    first = @inventory.reload.api_token
    post api_token_inventory_path(@inventory)
    assert_not_equal first, @inventory.reload.api_token
    assert_nil Inventory.find_by(api_token: first)
  end

  test "only the owner and admins generate tokens" do
    post api_token_inventory_path(@inventory)
    assert_redirected_to new_user_session_path

    sign_in @writer
    post api_token_inventory_path(@inventory)
    assert_equal I18n.t("flash.forbidden"), flash[:alert]
    assert_nil @inventory.reload.api_token
  end

  test "the token is shown only on the settings tab of managers" do
    @inventory.regenerate_api_token
    [nil, @writer].each do |viewer|
      sign_in viewer if viewer
      get inventory_path(@inventory, tab: "settings")
      assert_no_match(/#{@inventory.api_token}/, response.body)
    end
  end

  test "the section is translated to Uzbek" do
    @owner.update!(locale: "uz")
    sign_in @owner
    get inventory_path(@inventory, tab: "settings")
    assert_translated
    assert_select "#api-access h2", I18n.t("api_token.title", locale: :uz)
  end
end
