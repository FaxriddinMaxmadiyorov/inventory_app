require "test_helper"

class DropboxClientTest < ActiveSupport::TestCase
  TOKEN = { access_token: "ACCESS", token_type: "bearer", expires_in: 14_400 }.freeze
  STORED = { name: "a.json", path_display: "/a.json", id: "id:1" }.freeze

  def client
    Dropbox::Client.new(app_key: "key", app_secret: "secret", refresh_token: "refresh")
  end

  test "exchanges the refresh token, then uploads the file" do
    with_dropbox([200, TOKEN], [200, STORED]) do |calls|
      assert_equal "/a.json", client.upload(path: "/a.json", content: '{"a":1}')

      token_uri, token_request = calls[0]
      assert_equal "https://api.dropboxapi.com/oauth2/token", token_uri.to_s
      assert_equal "Basic #{Base64.strict_encode64('key:secret')}", token_request["Authorization"]
      assert_equal({ "grant_type" => "refresh_token", "refresh_token" => "refresh" }, URI.decode_www_form(token_request.body).to_h)

      uri, request = calls[1]
      assert_equal "https://content.dropboxapi.com/2/files/upload", uri.to_s
      assert_equal "Bearer ACCESS", request["Authorization"]
      assert_equal "application/octet-stream", request["Content-Type"]
      assert_equal({ "path" => "/a.json", "mode" => "add", "autorename" => true, "mute" => false }, JSON.parse(request["Dropbox-API-Arg"]))
      assert_equal '{"a":1}', request.body
      assert_equal 2, calls.size
    end
  end

  test "returns the name Dropbox chose when the requested one was taken" do
    with_dropbox([200, TOKEN], [200, STORED.merge(path_display: "/a (1).json")]) do
      assert_equal "/a (1).json", client.upload(path: "/a.json", content: "{}")
    end
  end

  test "a rejected refresh token raises with the description and stops there" do
    with_dropbox([400, { error: "invalid_grant", error_description: "refresh token is invalid or revoked" }]) do |calls|
      error = assert_raises(Dropbox::Error) { client.upload(path: "/a.json", content: "{}") }
      assert_equal "refresh token is invalid or revoked", error.message
      assert_equal 1, calls.size
    end
  end

  test "an API error raises with its summary" do
    with_dropbox([200, TOKEN], [409, { error_summary: "path/no_write_permission/..", error: { ".tag" => "path" } }]) do
      assert_equal "path/no_write_permission/..", assert_raises(Dropbox::Error) { client.upload(path: "/a.json", content: "{}") }.message
    end
  end

  test "a plain text error is passed on, a long page is replaced by the status" do
    with_dropbox([200, TOKEN], [400, 'Error in call to API function "files/upload": bad path']) do
      assert_match(/bad path/, assert_raises(Dropbox::Error) { client.upload(path: "a", content: "{}") }.message)
    end
    with_dropbox([200, TOKEN], [503, "<html>#{'x' * 300}</html>"]) do
      assert_equal "Dropbox answered with HTTP 503", assert_raises(Dropbox::Error) { client.upload(path: "/a.json", content: "{}") }.message
    end
  end

  test "missing settings raise before any request is made" do
    with_dropbox do |calls|
      assert_raises(Dropbox::Error) { Dropbox::Client.new(app_key: "", app_secret: nil, refresh_token: nil).upload(path: "/a.json", content: "{}") }
      assert_empty calls
    end
  end

  test "outside with_dropbox the tests cannot reach the network" do
    assert_raises(RuntimeError) { client.upload(path: "/a.json", content: "{}") }
  end
end
