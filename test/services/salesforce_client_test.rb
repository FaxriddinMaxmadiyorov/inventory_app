require "test_helper"

class SalesforceClientTest < ActiveSupport::TestCase
  TOKEN = { access_token: "TOKEN", instance_url: "https://acme.my.salesforce.com" }.freeze
  CREATED = { hasErrors: false, results: [{ referenceId: "account", id: "001A" }, { referenceId: "contact", id: "003C" }] }.freeze

  def client
    Salesforce::Client.new(domain: "acme.my.salesforce.com", client_id: "key", client_secret: "secret")
  end

  def create
    client.create_account_with_contact(account: { Name: "Acme" }, contact: { LastName: "Smith", Email: "smith@example.com" })
  end

  test "asks for a token, then creates the account with its contact in one request" do
    with_salesforce([200, TOKEN], [201, CREATED]) do |calls|
      assert_equal({ account_id: "001A", contact_id: "003C" }, create)

      token_uri, token_request = calls[0]
      assert_equal "https://acme.my.salesforce.com/services/oauth2/token", token_uri.to_s
      assert_equal({ "grant_type" => "client_credentials", "client_id" => "key", "client_secret" => "secret" },
                   URI.decode_www_form(token_request.body).to_h)

      uri, request = calls[1]
      assert_equal "https://acme.my.salesforce.com/services/data/#{Salesforce::Client::API_VERSION}/composite/tree/Account", uri.to_s
      assert_equal "Bearer TOKEN", request["Authorization"]
      assert_equal "application/json", request["Content-Type"]

      records = JSON.parse(request.body).fetch("records")
      assert_equal 1, records.size
      record = records.first
      assert_equal({ "type" => "Account", "referenceId" => "account" }, record["attributes"])
      assert_equal "Acme", record["Name"]
      contacts = record.dig("Contacts", "records")
      assert_equal 1, contacts.size
      contact = contacts.first
      assert_equal({ "type" => "Contact", "referenceId" => "contact" }, contact["attributes"])
      assert_equal "Smith", contact["LastName"]
      assert_equal 2, calls.size
    end
  end

  test "API calls go to the instance_url from the token answer" do
    with_salesforce([200, TOKEN.merge(instance_url: "https://moved.my.salesforce.com")], [201, CREATED]) do |calls|
      create
      assert_equal "moved.my.salesforce.com", calls[1][0].host
    end
  end

  test "a rejected token request raises with the description and stops there" do
    with_salesforce([400, { error: "invalid_client", error_description: "invalid client credentials" }]) do |calls|
      error = assert_raises(Salesforce::Error) { create }
      assert_equal "invalid client credentials", error.message
      assert_equal 1, calls.size
    end
  end

  test "a validation error from the tree resource raises with its message" do
    failed = { hasErrors: true, results: [{ referenceId: "contact", errors: [{ statusCode: "REQUIRED_FIELD_MISSING", message: "Required fields are missing: [LastName]" }] }] }
    with_salesforce([200, TOKEN], [400, failed]) do
      error = assert_raises(Salesforce::Error) { create }
      assert_equal "Required fields are missing: [LastName]", error.message
    end
  end

  test "a generic API error (array answer) raises with its message" do
    with_salesforce([200, TOKEN], [401, [{ errorCode: "INVALID_SESSION_ID", message: "Session expired or invalid" }]]) do
      assert_equal "Session expired or invalid", assert_raises(Salesforce::Error) { create }.message
    end
  end

  test "an answer that is not JSON raises with the HTTP status" do
    with_salesforce([200, TOKEN], [503, "<html>Service Unavailable</html>"]) do
      assert_equal "Salesforce answered with HTTP 503", assert_raises(Salesforce::Error) { create }.message
    end
  end

  test "missing settings raise before any request is made" do
    with_salesforce do |calls|
      assert_raises(Salesforce::Error) { Salesforce::Client.new(domain: "", client_id: nil, client_secret: nil).create_account_with_contact(account: {}, contact: {}) }
      assert_empty calls
    end
  end

  test "the domain may be given with the scheme" do
    with_salesforce([200, TOKEN], [201, CREATED]) do |calls|
      Salesforce::Client.new(domain: "https://acme.my.salesforce.com/", client_id: "key", client_secret: "secret")
                        .create_account_with_contact(account: { Name: "Acme" }, contact: { LastName: "Smith" })
      assert_equal "https://acme.my.salesforce.com/services/oauth2/token", calls[0][0].to_s
    end
  end

  test "outside with_salesforce the tests cannot reach the network" do
    assert_raises(RuntimeError) { create }
  end
end
