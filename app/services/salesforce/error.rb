module Salesforce
  # Anything that went wrong while talking to Salesforce: no credentials, network
  # failure, rejected token request, validation error returned by the API.
  class Error < StandardError; end
end
