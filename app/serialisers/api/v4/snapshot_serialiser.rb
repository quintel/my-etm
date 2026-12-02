# frozen_string_literal: true

module Api
  module V4
    class SnapshotSerialiser
      def initialize(scenario_id)
        @scenario_id = scenario_id
      end

      def as_json(*)
        { scenario_id: scenario_id }
      end

      private

      attr_reader :scenario_id
    end
  end
end
