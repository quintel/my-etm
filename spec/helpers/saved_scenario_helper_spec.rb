# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SavedScenarioHelper, type: :helper do
  include ActiveSupport::Testing::TimeHelpers

  describe '#updated_label' do
    around { |example| travel_to(Time.zone.local(2026, 12, 18, 14, 0)) { example.run } }

    it 'says just now within the first minute' do
      expect(helper.updated_label(20.seconds.ago)).to eq('Just now')
    end

    it 'counts minutes within the hour' do
      expect(helper.updated_label(59.minutes.ago)).to eq('59 minutes ago')
    end

    it 'counts whole hours within the day' do
      expect(helper.updated_label(150.minutes.ago)).to eq('2 hours ago')
    end

    it 'shows the date from a day on' do
      expect(helper.updated_label(1.day.ago)).to eq('17 Dec 2026')
    end

    it 'treats a time slightly in the future as just now' do
      expect(helper.updated_label(1.minute.from_now)).to eq('Just now')
    end

    it 'uses Dutch' do
      I18n.with_locale(:nl) do
        expect(helper.updated_label(3.hours.ago)).to eq('3 uur geleden')
      end
    end
  end
end
