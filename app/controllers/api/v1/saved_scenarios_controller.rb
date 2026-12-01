module Api
  module V1
    class SavedScenariosController < BaseController
      check_authorization

      load_and_authorize_resource(class: SavedScenario, only: %i[index create show update destroy discard])

      # GET /saved_scenarios or /saved_scenarios.json
      def index
        base =
          if params[:scope] == "all"
            SavedScenario.accessible_by(current_ability)
          elsif current_user
            current_user
              .saved_scenarios
              .accessible_by(current_ability)
          else
            SavedScenario.none
          end

        @saved_scenarios = base
          .available
          .includes(:featured_scenario, :users)
          .order(updated_at: :desc)

        render json: @saved_scenarios
      end

      # GET /saved_scenarios/:id
      def show
        render json: @saved_scenario
      end

      # POST api/v1/saved_scenarios
      def create
        result = SavedScenario::Create.call(
          engine_client(scenario: nil, version: active_version),
          saved_scenario_params.merge(version: active_version.tag),
          current_user
        )

        if result.success?
          render json: result.value!, status: :created
        else
          render json: { errors: failure_messages(result.failure) }, status: :unprocessable_entity
        end
      end

      # PATCH/PUT api/v1/saved_scenarios/1
      def update
        result = SavedScenario::Update.call(
          engine_client(scenario: @saved_scenario),
          @saved_scenario,
          saved_scenario_params.except(:version),
          user: current_user
        )

        if result.success?
          render json: result.value!, status: :ok
        else
          render json: { errors: failure_messages(result.failure) }, status: :unprocessable_entity
        end
      end

      # DELETE /saved_scenarios/1 or /saved_scenarios/1.json
      def destroy
        result = SavedScenario::Purge.call(@saved_scenario, current_user)

        if result.success?
          render json: { message: "Scenario deleted successfully" }, status: :ok
        elsif (errors = failure_messages(result.failure)).any?
          render json: { errors: }, status: :unprocessable_entity
        else
          render json: { error: "Failed to delete scenario" }, status: :unprocessable_entity
        end
      end

      # PUT /saved_scenarios/1/discard
      def discard
        unless @saved_scenario.discarded?
          @saved_scenario.discarded_at = Time.zone.now

          unless @saved_scenario.save(touch: false)
            errors = @saved_scenario.errors.full_messages
            errors = [ "Failed to discard scenario" ] if errors.empty?

            render json: { errors: errors }, status: :unprocessable_content
            return
          end
        end

        render json: { message: "Scenario discarded successfully" }, status: :ok
      end

      private

      # The service answers a dry-monads failure: the record's errors when the caller is at fault,
      # or a [:upstream, messages] pair when something this request depends on failed. V1 renders
      # both as the same list of strings, as it always has.
      def failure_messages(failure)
        failure.is_a?(Array) ? failure.last : failure.full_messages
      end

      # Only allow a list of trusted parameters through.
      def saved_scenario_params
        params.require(:saved_scenario).permit(
          :scenario_id, :title, :version,
          :description, :area_code, :end_year, :private, :discarded
        )
      end

      def engine_client(scenario:, version: scenario.version)
        MyEtm::Auth.engine_client(current_user, version, scenario:, scopes: current_scopes)
      end

      def active_version
        requested_version(saved_scenario_params[:version])
      end
    end
  end
end
