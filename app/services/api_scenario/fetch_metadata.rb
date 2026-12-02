# frozen_string_literal: true

# Reads an ETEngine Session's metadata.
#
# http_client - A client for the Version's ETEngine, granted to read the Session.
# scenario_id - The ID of the Session.
#
# Returns a Dry::Monads::Result with the metadata hash, empty when the Session has none. Any failure
# is an [:upstream, messages] pair.
class ApiScenario::FetchMetadata
  extend Dry::Initializer
  include Service
  include Dry::Monads[:result]

  param :http_client
  param :scenario_id

  def call
    Success(http_client.get("/api/v3/scenarios/#{scenario_id}").body["metadata"] || {})
  rescue Faraday::Error => e
    Sentry.capture_exception(e)
    Failure([ :upstream, [ "Failed to read the session from ETEngine" ] ])
  end
end
