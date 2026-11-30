# frozen_string_literal: true

# Creates a new SavedScenario based on the given scenario id.
#
# saved_scenario  - The scenario to be updated
# scenario_id     - The ID of the scenario to be saved.
# settings        - Optional extra scenario data to be sent to ETEngine when
#                   creating the new API scenario.
#
# Returns a Dry::Monads::Result with the saved scenario. A failure carries the record's errors, or
# an [:upstream, messages] pair when ETEngine failed to bind the scenario's Session
class SavedScenario::Create
  extend Dry::Initializer
  include Service
  include Dry::Monads[:result]

  param :http_client
  param :saved_scenario_params
  param :user

  def call
    return failure unless saved_scenario.valid?
    return bind_result if bind_result.failure?

    # Setting the owner saves the record, so it waits until ETEngine has bound the Session
    saved_scenario.user = user
    saved_scenario.save
    enqueue_callbacks

    Success(saved_scenario)
  end

  private

  def bind_result
    @bind_result ||= ApiScenario::SetBound.bind_into(user, saved_scenario, saved_scenario.all_scenario_ids)
  end

  def saved_scenario
    @saved_scenario ||= SavedScenario.new(saved_scenario_attrs)
  end

  def scenario_id
    saved_scenario.scenario_id
  end

  # The owner is set only after the bind: assigning it creates the owner's role, which saves the record
  def saved_scenario_attrs
    params.merge(
      private: params.fetch(:private, user.private_scenarios),
      version: version,
      area_code: area_code,
      end_year: end_year
    )
  end

  def params
    @params ||= saved_scenario_params.to_h.with_indifferent_access
  end

  # Stable version tag
  def version
    Version.find_by(tag: params[:version]) || Version.default
  end

  # Part of a fix for API v1: clients that omit area_code and end_year get them from the API
  # scenario. Without an http_client they stay blank, so validation fails the create.
  def area_code
    params[:area_code] || inferred["area_code"]
  end

  def end_year
    params[:end_year] || inferred["end_year"]
  end

  def inferred
    return {} unless http_client && params[:scenario_id]

    @inferred ||= http_client.get("/api/v3/scenarios/#{params[:scenario_id]}").body
  end

  def enqueue_callbacks
    SavedScenarioCallbacksJob.perform_later(
      scenario_id,
      user.id,
      version.tag,
      [ :protect, :tag_version, :set_privacy ],
      saved_scenario_id: saved_scenario.id
    )
  end

  def failure
    Failure(saved_scenario.errors)
  end
end
