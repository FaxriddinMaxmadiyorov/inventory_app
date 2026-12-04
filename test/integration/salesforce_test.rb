require "test_helper"

class SalesforceTest < ActionDispatch::IntegrationTest
  TOKEN = { access_token: "TOKEN", instance_url: "https://acme.my.salesforce.com" }.freeze
  CREATED = { hasErrors: false, results: [{ referenceId: "account", id: "001A" }, { referenceId: "contact", id: "003C" }] }.freeze
  FORM = { company: " Acme Ltd ", website: "https://acme.example", phone: "+998 90 123 45 67", first_name: "Jane", last_name: "Roe", title: "" }.freeze

  setup do
    @user = create_user("Jane Roe")
    @stranger = create_user("Stranger")
    @admin = create_user("Admin", admin: true)
  end

  test "the action is shown only to the user and to admins" do
    with_salesforce do
      get user_path(@user)
      assert_select "#salesforce-action", 0

      sign_in @stranger
      get user_path(@user)
      assert_select "#salesforce-action", 0
      get new_user_salesforce_profile_path(@user)
      assert_response :redirect
      assert_equal I18n.t("flash.forbidden"), flash[:alert]
      post user_salesforce_profile_path(@user), params: { salesforce_profile: FORM }
      assert_equal I18n.t("flash.forbidden"), flash[:alert]

      [@user, @admin].each do |viewer|
        sign_in viewer
        get user_path(@user)
        assert_select "#salesforce-action[href=?]", new_user_salesforce_profile_path(@user)
      end
    end
    assert_nil @user.reload.salesforce_account_id
  end

  test "guests are sent to the sign-in page" do
    get new_user_salesforce_profile_path(@user)
    assert_redirected_to new_user_session_path
    post user_salesforce_profile_path(@user), params: { salesforce_profile: FORM }
    assert_redirected_to new_user_session_path
  end

  test "the form is prefilled from the account and rendered in both languages" do
    sign_in @user
    with_salesforce do
      get new_user_salesforce_profile_path(@user)
      assert_response :success
      assert_translated
      assert_select "input[name=?][value=?]", "salesforce_profile[first_name]", "Jane"
      assert_select "input[name=?][value=?]", "salesforce_profile[last_name]", "Roe"
      assert_select "input[disabled][value=?]", @user.email

      @user.update!(locale: "uz")
      get new_user_salesforce_profile_path(@user)
      assert_translated
      assert_select "h1", I18n.t("salesforce.title", locale: :uz)
      assert_select "label", I18n.t("activemodel.attributes.salesforce_profile.company", locale: :uz)
    end
  end

  test "the user sends the form and the Salesforce IDs are stored" do
    sign_in @user
    with_salesforce([200, TOKEN], [201, CREATED]) do |calls|
      post user_salesforce_profile_path(@user), params: { salesforce_profile: FORM }
      assert_redirected_to user_path(@user)
      assert_equal 2, calls.size

      record = JSON.parse(calls[1][1].body)["records"].first
      assert_equal({ "type" => "Account", "referenceId" => "account" }, record.delete("attributes"))
      contact = record.delete("Contacts")["records"].first
      assert_equal({ "Name" => "Acme Ltd", "Website" => "https://acme.example", "Phone" => "+998 90 123 45 67" }, record)
      assert_equal({ "type" => "Contact", "referenceId" => "contact" }, contact.delete("attributes"))
      # the empty title is left out, the e-mail comes from the account
      assert_equal({ "FirstName" => "Jane", "LastName" => "Roe", "Phone" => "+998 90 123 45 67", "Email" => @user.email }, contact)

      @user.reload
      assert_equal %w[001A 003C], [@user.salesforce_account_id, @user.salesforce_contact_id]

      follow_redirect!
      assert_select ".alert-success", /#{Regexp.escape(I18n.t('salesforce.sent'))}/
      assert_select "#salesforce-status"
      assert_select "#salesforce-action", 0
    end
  end

  test "an admin can send another user and the contact gets that user's e-mail" do
    sign_in @admin
    with_salesforce([200, TOKEN], [201, CREATED]) do |calls|
      post user_salesforce_profile_path(@user), params: { salesforce_profile: FORM }
      assert_equal @user.email, JSON.parse(calls[1][1].body).dig("records", 0, "Contacts", "records", 0, "Email")
    end
    assert_equal "001A", @user.reload.salesforce_account_id
    assert_nil @admin.reload.salesforce_account_id
  end

  test "a user is sent only once" do
    @user.update!(salesforce_account_id: "001A", salesforce_contact_id: "003C")
    sign_in @user
    with_salesforce do |calls|
      get new_user_salesforce_profile_path(@user)
      assert_redirected_to user_path(@user)
      post user_salesforce_profile_path(@user), params: { salesforce_profile: FORM }
      assert_redirected_to user_path(@user)
      assert_equal I18n.t("salesforce.already_sent"), flash[:notice]
      assert_empty calls
    end
  end

  test "invalid input is shown in the form and nothing is sent" do
    sign_in @user
    with_salesforce do |calls|
      post user_salesforce_profile_path(@user), params: { salesforce_profile: FORM.merge(company: " ", last_name: "") }
      assert_response :unprocessable_entity
      assert_translated
      assert_select ".alert-danger li", 2
      assert_select "input.is-invalid", 2
      assert_select "input[name=?][value=?]", "salesforce_profile[first_name]", "Jane"
      assert_empty calls
    end
  end

  test "an error from Salesforce is shown and the form keeps its values" do
    sign_in @user
    failed = { hasErrors: true, results: [{ referenceId: "account", errors: [{ statusCode: "STRING_TOO_LONG", message: "Account Name: data value too large" }] }] }
    with_salesforce([200, TOKEN], [400, failed]) do
      post user_salesforce_profile_path(@user), params: { salesforce_profile: FORM }
      assert_response :bad_gateway
      assert_select ".alert-danger", /Account Name: data value too large/
      assert_select "input[name=?][value=?]", "salesforce_profile[company]", " Acme Ltd "
    end
    assert_nil @user.reload.salesforce_account_id
  end

  test "without the settings the action is hidden and the form is closed" do
    sign_in @user
    without_salesforce_settings do
      get user_path(@user)
      assert_select "#salesforce-action", 0
      get new_user_salesforce_profile_path(@user)
      assert_redirected_to user_path(@user)
      assert_equal I18n.t("salesforce.not_configured"), flash[:alert]
    end
  end
end
