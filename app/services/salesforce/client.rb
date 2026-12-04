require "net/http"
require "json"

module Salesforce
  # Small client for the Salesforce REST API.
  #
  # Authorization: OAuth 2.0 client credentials flow (server to server, no browser).
  # The token request returns access_token and instance_url; API calls go to
  # instance_url with the "Authorization: Bearer <token>" header.
  #
  # A token is requested for every call and is not stored: the response has no
  # expiry time and the form is submitted rarely.
  class Client
    API_VERSION = "v62.0"
    TIMEOUT = 10 # seconds, for opening the connection and for reading the answer
    SETTINGS = %w[SALESFORCE_DOMAIN SALESFORCE_CLIENT_ID SALESFORCE_CLIENT_SECRET].freeze

    def self.configured?
      SETTINGS.all? { |key| ENV[key].present? }
    end

    def initialize(domain: ENV["SALESFORCE_DOMAIN"], client_id: ENV["SALESFORCE_CLIENT_ID"],
                   client_secret: ENV["SALESFORCE_CLIENT_SECRET"])
      @domain = domain.to_s.sub(%r{\Ahttps://}, "").chomp("/")
      @client_id = client_id
      @client_secret = client_secret
    end

    # Creates an Account and a Contact that belongs to it with one request
    # (sObject Tree resource), so either both records appear or none.
    #
    #   account: { Name: "Acme", Phone: "..." }
    #   contact: { LastName: "Smith", Email: "..." }
    #
    # Returns { account_id: "001...", contact_id: "003..." }.
    def create_account_with_contact(account:, contact:)
      session = authenticate
      records = [
        { attributes: { type: "Account", referenceId: "account" } }.merge(account).merge(
          Contacts: { records: [{ attributes: { type: "Contact", referenceId: "contact" } }.merge(contact)] }
        )
      ]

      uri = URI("#{session[:instance_url]}/services/data/#{API_VERSION}/composite/tree/Account")
      request = Net::HTTP::Post.new(uri)
      request["Authorization"] = "Bearer #{session[:access_token]}"
      request["Content-Type"] = "application/json"
      # A developer org warns about look-alike records; without this header such a
      # warning rejects the request, for example when two users work for one company.
      request["Sforce-Duplicate-Rule-Header"] = "allowSave=true"
      request.body = JSON.generate(records: records)

      response = perform(uri, request)
      data = parse(response)
      raise Error, error_message(data, response) unless response.code.to_i == 201 && data.is_a?(Hash) && !data["hasErrors"]

      ids = data.fetch("results", []).to_h { |result| [result["referenceId"], result["id"]] }
      { account_id: ids["account"], contact_id: ids["contact"] }
    end

    private

    def authenticate
      raise Error, "Salesforce is not configured" if [@domain, @client_id, @client_secret].any?(&:blank?)

      uri = URI("https://#{@domain}/services/oauth2/token")
      request = Net::HTTP::Post.new(uri)
      request.set_form_data(grant_type: "client_credentials", client_id: @client_id, client_secret: @client_secret)

      response = perform(uri, request)
      data = parse(response)
      unless response.code.to_i == 200 && data.is_a?(Hash) && data["access_token"].present? && data["instance_url"].present?
        raise Error, error_message(data, response)
      end

      { access_token: data["access_token"], instance_url: data["instance_url"] }
    end

    # The only place that touches the network.
    def perform(uri, request)
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
        http.request(request)
      end
    rescue Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError => e
      raise Error, "Salesforce is unreachable (#{e.class.name})"
    end

    def parse(response)
      JSON.parse(response.body.to_s)
    rescue JSON::ParserError
      nil
    end

    # Salesforce reports errors in three shapes:
    #   token request:  { "error": "invalid_client", "error_description": "..." }
    #   sObject Tree:   { "hasErrors": true, "results": [{ "referenceId": "contact", "errors": [{ "message": "..." }] }] }
    #   everything else: [{ "errorCode": "INVALID_SESSION_ID", "message": "..." }]
    def error_message(data, response)
      messages =
        case data
        when Hash
          if data["results"].is_a?(Array)
            data["results"].flat_map { |result| Array(result["errors"]).map { |error| error["message"] } }
          else
            [data["error_description"] || data["error"]]
          end
        when Array
          data.map { |error| error["message"] if error.is_a?(Hash) }
        else
          []
        end
      messages = messages.compact.map(&:to_s).reject(&:empty?)
      messages.empty? ? "Salesforce answered with HTTP #{response.code}" : messages.join(" ")
    end
  end
end
