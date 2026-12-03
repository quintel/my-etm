# frozen_string_literal: true

module Api
  module V4
    # Explicit attribute allow-list for an Announcement: the banner text, in each language.
    class AnnouncementSerialiser
      def initialize(announcement)
        @announcement = announcement
      end

      def as_json(*)
        { body_en: announcement.body_en, body_nl: announcement.body_nl }
      end

      private

      attr_reader :announcement
    end
  end
end
