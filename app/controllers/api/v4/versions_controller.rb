# frozen_string_literal: true

module Api
  module V4
    class VersionsController < BaseController
      skip_before_action :require_user

      authorize_resource(class: Version, only: %i[index])

      # GET /api/v4/versions
      #
      # The versions the apps list, or only the one tagged `tag`. Newest first with `sort=desc`.
      # A short list, so it is answered on one page.
      def index
        versions = Version.visible
        versions = versions.where(tag: filters[:tag]) if filters[:tag].present?
        versions = versions.order(created_at: :desc) if filters[:sort] == "desc"

        render_collection(versions, with: VersionSerialiser)
      end

      private

      def filters
        params.permit(:tag, :sort)
      end
    end
  end
end
