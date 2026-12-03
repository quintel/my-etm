# frozen_string_literal: true

# Creates an ETEngine Session with input values interpolated from another Session, for an earlier
# end year.
#
# http_client       - A client for the Version's ETEngine, granted to clone the source Session, and to
#                     read the start Session when there is one.
# scenario_id       - The ID of the source Session.
# end_year          - The end year of the new Session.
# start_scenario_id - Optionally, a Session with an earlier end year to interpolate from, rather than
#                     the area's start year.
# private           - Optionally, whether the new Session is private, rather than following the source.
#
# Returns a Dry::Monads::Result with the new Session's JSON. A refusal carries ETEngine's errors
# under end_year, as they are all about the year, and any other failure an [:upstream, messages] pair.
class ApiScenario::Interpolate
  extend Dry::Initializer
  include Service
  include Dry::Monads[:result]

  param :http_client
  param :scenario_id
  param :end_year
  option :start_scenario_id, optional: true
  option :private, optional: true

  def call
    Success(http_client.post("/api/v3/scenarios/#{scenario_id}/interpolate", { end_year:, start_scenario_id:, private: }.compact).body)
  rescue Faraday::UnprocessableEntityError => e
    Failure(end_year: Array(e.response[:body]["errors"]))
  rescue Faraday::Error => e
    Sentry.capture_exception(e)
    Failure([ :upstream, [ "Failed to interpolate scenario" ] ])
  end
end
