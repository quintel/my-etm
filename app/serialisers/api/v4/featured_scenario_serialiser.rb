# frozen_string_literal: true

module Api
  module V4
    # Explicit attribute allow-list for a FeaturedScenario: what ETModel and ETEngine read.
    #
    # It resolves through the saved scenario, its version and the owner, so a caller must preload
    # them.
    class FeaturedScenarioSerialiser
      def initialize(featured_scenario)
        @featured_scenario = featured_scenario
      end

      def as_json(*)
        {
          id: featured_scenario.id,
          saved_scenario_id: featured_scenario.saved_scenario_id,
          scenario_id: featured_scenario.scenario_id,
          title_en: featured_scenario.title_en,
          title_nl: featured_scenario.title_nl,
          group: featured_scenario.group,
          end_year: featured_scenario.end_year,
          version: featured_scenario.version.tag,
          author: featured_scenario.owner&.user_name || "No author"
        }
      end

      private

      attr_reader :featured_scenario
    end
  end
end
