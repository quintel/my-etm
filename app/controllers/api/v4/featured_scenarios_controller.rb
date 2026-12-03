# frozen_string_literal: true

module Api
  module V4
    class FeaturedScenariosController < BaseController
      skip_before_action :require_user

      authorize_resource(class: FeaturedScenario, only: %i[index])

      # GET /api/v4/featured_scenarios
      #
      # Every featured scenario, or those of the version tagged `version`. A short curated list, so
      # it is answered on one page.
      def index
        featured_scenarios = featured_scenarios_on(filters[:version])
          .includes(saved_scenario: :version, owner: :user)

        render_collection(featured_scenarios, with: FeaturedScenarioSerialiser)
      end

      private

      def filters
        params.permit(:version)
      end

      # An unknown tag matches no version, and so no featured scenario.
      def featured_scenarios_on(tag)
        return FeaturedScenario.all if tag.blank?

        FeaturedScenario.joins(:saved_scenario)
          .where(saved_scenario: { version: Version.find_by(tag:) })
      end
    end
  end
end
