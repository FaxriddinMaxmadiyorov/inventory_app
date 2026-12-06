require "net/http"
require "json"

module Dropbox
  # Small client for the Dropbox HTTP API: uploads a file to the folder of the app.
  #
  # Dropbox access tokens live for a few hours, so the application keeps a refresh
  # token (obtained once by hand, see README) and exchanges it for a fresh access
  # token before every upload.
  class Client
    TOKEN_URL = "https://api.dropboxapi.com/oauth2/token".freeze
    UPLOAD_URL = "https://content.dropboxapi.com/2/files/upload".freeze
    TIMEOUT = 10 # seconds, for opening the connection and for reading the answer
    SETTINGS = %w[DROPBOX_APP_KEY DROPBOX_APP_SECRET DROPBOX_REFRESH_TOKEN].freeze

    def self.configured?
      SETTINGS.all? { |key| ENV[key].present? }
    end

    def initialize(app_key: ENV["DROPBOX_APP_KEY"], app_secret: ENV["DROPBOX_APP_SECRET"],
                   refresh_token: ENV["DROPBOX_REFRESH_TOKEN"])
      @app_key = app_key
      @app_secret = app_secret
      @refresh_token = refresh_token
    end

    # Uploads content as a new file. path starts with "/" and is relative to the
    # app folder; it must be plain ASCII. If the name is taken Dropbox picks a free one.
    # Returns the path of the stored file.
    def upload(path:, content:)
      token = access_token

      uri = URI(UPLOAD_URL)
      request = Net::HTTP::Post.new(uri)
      request["Authorization"] = "Bearer #{token}"
      request["Content-Type"] = "application/octet-stream"
      # The file is the body of the request, so its parameters travel in a header.
      request["Dropbox-API-Arg"] = JSON.generate(path: path, mode: "add", autorename: true, mute: false)
      request.body = content

      response = perform(uri, request)
      data = parse(response)
      raise Error, error_message(data, response) unless response.code.to_i == 200 && data.is_a?(Hash)

      data["path_display"] || path
    end

    private

    def access_token
      raise Error, "Dropbox is not configured" if [@app_key, @app_secret, @refresh_token].any?(&:blank?)

      uri = URI(TOKEN_URL)
      request = Net::HTTP::Post.new(uri)
      request.basic_auth(@app_key, @app_secret)
      request.set_form_data(grant_type: "refresh_token", refresh_token: @refresh_token)

      response = perform(uri, request)
      data = parse(response)
      unless response.code.to_i == 200 && data.is_a?(Hash) && data["access_token"].present?
        raise Error, error_message(data, response)
      end

      data["access_token"]
    end

    # The only place that touches the network.
    def perform(uri, request)
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
        http.request(request)
      end
    rescue Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError => e
      raise Error, "Dropbox is unreachable (#{e.class.name})"
    end

    def parse(response)
      JSON.parse(response.body.to_s)
    rescue JSON::ParserError
      nil
    end

    # Dropbox reports errors in two shapes:
    #   token request: { "error": "invalid_grant", "error_description": "..." }
    #   API call:      { "error_summary": "path/conflict/file/..", "error": { ... } }
    # and sometimes as plain text.
    def error_message(data, response)
      message = (data["error_description"] || data["error_summary"] || (data["error"] if data["error"].is_a?(String))) if data.is_a?(Hash)
      message = response.body.to_s.strip if message.blank? && data.nil? && response.body.to_s.length < 200
      message.present? ? message : "Dropbox answered with HTTP #{response.code}"
    end
  end
end
