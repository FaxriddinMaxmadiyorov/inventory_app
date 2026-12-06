ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

Rails.application.try(:reload_routes_unless_loaded)

# Tests must never talk to the real Salesforce org, even when .env holds real keys.
Salesforce::Client.define_method(:perform) do |uri, _request|
  raise "Salesforce request to #{uri.host} from a test. Wrap the call in with_salesforce."
end

# The same for Dropbox.
Dropbox::Client.define_method(:perform) do |uri, _request|
  raise "Dropbox request to #{uri.host} from a test. Wrap the call in with_dropbox."
end

module ActiveSupport
  class TestCase
    def create_user(name = "User", **attributes)
      user = User.new({ name: name, email: "#{name.parameterize}-#{SecureRandom.hex(3)}@example.com", password: "secret123" }.merge(attributes))
      user.skip_confirmation!
      user.save!
      user
    end

    def create_inventory(owner, **attributes)
      owner.inventories.create!({ title: "Laptops" }.merge(attributes))
    end

    # Answers Salesforce requests from a prepared list instead of the network.
    # Each answer is [status, body]; the block receives the list of [uri, request]
    # pairs that the client tried to send. The real keys are hidden for that time.
    def with_salesforce(*answers)
      calls = []
      settings = Salesforce::Client::SETTINGS.to_h { |key| [key, ENV[key]] }
      ENV.update("SALESFORCE_DOMAIN" => "acme.my.salesforce.com", "SALESFORCE_CLIENT_ID" => "key", "SALESFORCE_CLIENT_SECRET" => "secret")
      guard = Salesforce::Client.instance_method(:perform)
      Salesforce::Client.define_method(:perform) do |uri, request|
        calls << [uri, request]
        status, body = answers.shift || raise("Unexpected Salesforce request: #{uri}")
        Struct.new(:code, :body).new(status.to_s, body.is_a?(String) ? body : body.to_json)
      end
      yield calls
    ensure
      Salesforce::Client.define_method(:perform, guard)
      ENV.update(settings)
    end

    # The same for Dropbox: answers are [status, body], the block receives the requests.
    def with_dropbox(*answers)
      calls = []
      settings = (Dropbox::Client::SETTINGS + ["DROPBOX_FOLDER"]).to_h { |key| [key, ENV[key]] }
      ENV.update("DROPBOX_APP_KEY" => "key", "DROPBOX_APP_SECRET" => "secret", "DROPBOX_REFRESH_TOKEN" => "refresh", "DROPBOX_FOLDER" => nil)
      guard = Dropbox::Client.instance_method(:perform)
      Dropbox::Client.define_method(:perform) do |uri, request|
        calls << [uri, request]
        status, body = answers.shift || raise("Unexpected Dropbox request: #{uri}")
        Struct.new(:code, :body).new(status.to_s, body.is_a?(String) ? body : body.to_json)
      end
      yield calls
    ensure
      Dropbox::Client.define_method(:perform, guard)
      ENV.update(settings)
    end

    def without_dropbox_settings
      settings = Dropbox::Client::SETTINGS.to_h { |key| [key, ENV[key]] }
      Dropbox::Client::SETTINGS.each { |key| ENV.delete(key) }
      yield
    ensure
      ENV.update(settings)
    end

    def without_salesforce_settings
      settings = Salesforce::Client::SETTINGS.to_h { |key| [key, ENV[key]] }
      Salesforce::Client::SETTINGS.each { |key| ENV.delete(key) }
      yield
    ensure
      ENV.update(settings)
    end
  end
end

module ActionDispatch
  class IntegrationTest
    include Devise::Test::IntegrationHelpers

    def json
      JSON.parse(response.body)
    end

    def assert_translated
      assert_no_match(/translation[ _]missing/i, response.body)
    end
  end
end
