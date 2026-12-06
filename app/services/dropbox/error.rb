module Dropbox
  # Anything that went wrong while talking to Dropbox: no credentials, network
  # failure, rejected token request, error returned by the upload.
  class Error < StandardError; end
end
