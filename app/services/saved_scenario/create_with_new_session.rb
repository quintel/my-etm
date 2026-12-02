# frozen_string_literal: true

# Creates a SavedScenario whose Session MyETM creates itself: fresh from an area_code and end_year,
# or from a source the caller can read, interpolated when the end_year differs from the source's.
# An interpolation runs from the start's end year when there is a start, else from the area's start
# year.
#
# http_client - A client for ETEngine on the source's Version, or the requested one when there is no
#               source, granted on the source's Sessions.
# user        - The user creating the scenario, who owns it.
# attributes  - The validated request members.
# source      - The SavedScenario to copy, already authorised for reading, or nil.
# start       - The SavedScenario to interpolate from, already authorised, or nil.
#
# Returns a Dry::Monads::Result.
class SavedScenario::CreateWithNewSession
  extend Dry::Initializer
  include Service
  include Dry::Monads[:result]
  include Dry::Monads::Do.for(:call)

  param :http_client
  param :user
  param :attributes
  option :source, optional: true
  option :start, optional: true

  def call
    yield matching_version
    yield interpolating_start
    session = yield create_session

    SavedScenario::Create.call(http_client, saved_scenario_attributes(session), user)
  end

  private

  def matching_version
    return Success() if source.nil? || attributes[:version] == source.version.tag

    Failure(version: [ "must match the source's version, #{source.version.tag}" ])
  end

  # A start sets where an interpolation begins, so it means nothing without one.
  def interpolating_start
    return Success() if start.nil?
    return Failure(start: [ "needs an end_year that differs from the source's" ]) unless interpolating?
    return Success() if start.version == source.version

    Failure(start: [ "must be on the source's version, #{source.version.tag}" ])
  end

  # ETEngine's interpolation takes no privacy, so the saved scenario's callbacks set it there
  def create_session
    if interpolating?
      ApiScenario::Interpolate.call(
        http_client, source.scenario_id, attributes[:end_year], start_scenario_id: start&.scenario_id
      )
    else
      ApiScenario::Create.call(http_client, session_attributes.merge(private: private?))
    end
  end

  def session_attributes
    source ? { scenario_id: source.scenario_id } : attributes.slice(:area_code, :end_year)
  end

  def interpolating?
    source&.interpolates_to?(attributes[:end_year])
  end

  # A copy carries its sources' inputs, so it is private when any of them is
  def private?
    attributes.fetch(:private) { source ? [ source, start ].compact.any?(&:private) : user.private_scenarios }
  end

  def saved_scenario_attributes(session)
    attributes.slice(:title, :description, :version).merge(
      scenario_id: session["id"],
      area_code: session["area_code"],
      end_year: session["end_year"],
      private: private?
    )
  end
end
