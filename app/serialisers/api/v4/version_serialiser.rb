# frozen_string_literal: true

module Api
  module V4
    # Explicit attribute allow-list for a Version: what the apps' version menus read.
    class VersionSerialiser
      def initialize(version)
        @version = version
      end

      def as_json(*)
        {
          tag: version.tag,
          label: version.label,
          released_on: version.released_on&.iso8601,
          model_url: version.model_url,
          engine_url: version.engine_url
        }
      end

      private

      attr_reader :version
    end
  end
end
