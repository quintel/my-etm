# frozen_string_literal: true

module Api
  module V4
    class AnnouncementsController < BaseController
      skip_before_action :require_user

      authorize_resource(class: Announcement, only: %i[index])

      # GET /api/v4/announcements
      #
      # The active announcement of the version tagged `version`, or of the default version when
      # there is none. An unknown tag has no announcement.
      def index
        render_collection(
          Announcement.active.where(version: announced_version), with: AnnouncementSerialiser
        )
      end

      private

      def filters
        params.permit(:version)
      end

      def announced_version
        tag = filters[:version]

        tag.present? ? Version.find_by(tag:) : Version.default
      end
    end
  end
end
