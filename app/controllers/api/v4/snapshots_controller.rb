# frozen_string_literal: true

module Api
  module V4
    # Saving from the API: the current Session becomes a Snapshot, and a clone of it becomes current
    class SnapshotsController < BaseController
      # Anyone who can read the Scenario can list its Snapshots
      before_action :require_user, only: %i[create]

      load_and_authorize_resource :saved_scenario

      before_action only: %i[create] do
        authorize!(:update, @saved_scenario)
      end

      before_action :reject_discarded_scenario

      # GET /api/v4/saved_scenarios/:saved_scenario_id/snapshots
      def index
        render_collection(@saved_scenario.scenario_id_history, with: SnapshotSerialiser)
      end

      # POST /api/v4/saved_scenarios/:saved_scenario_id/snapshots
      def create
        render_write(snapshot, with: SavedScenarioSerialiser, status: :created)
      end

      private

      def snapshot
        client = engine_client(scenario: @saved_scenario)
        scenario_id = @saved_scenario.scenario_id

        # Metadata goes with
        ApiScenario::FetchMetadata.call(client, scenario_id)
          .bind { |metadata| ApiScenario::Create.call(client, { scenario_id:, metadata: }) }
          .bind { |clone| SavedScenario::UpsertScenario.call(client, @saved_scenario, clone["id"], user: current_user) }
      end

      def request_members
        []
      end
    end
  end
end
