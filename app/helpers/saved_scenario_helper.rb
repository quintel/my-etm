# frozen_string_literal: true

module SavedScenarioHelper
  # Returns true if there is a special warning for the scenario
  #
  # Current use: dataset 2023 update for Dutch regions. Show banner
  # when scenario on latest with elegible dataset and updated before Oct 2nd
  def warning_for(saved_scenario)
    return false unless saved_scenario.version.default
    return false unless saved_scenario.updated_at < Date.new(2024, 10, 2)

    %w[GM ES PV].any? { |code| saved_scenario.area_code.start_with?(code) } && saved_scenario.area_code != "ES_spain"
  end

  # Admins edit featured scenarios through the feature form instead
  def can_edit_scenario_details?(saved_scenario)
    return false if saved_scenario.discarded?
    return false if current_user&.admin? && saved_scenario.featured?

    can?(:update, saved_scenario)
  end

  # "5 minutes ago" / "3 hours ago" within a day, else the date. Relative times are right in every
  # time zone; the app runs in UTC, so a clock time would be off for users outside it.
  def updated_label(time)
    age = [Time.current - time, 0].max

    if age < 1.hour
      t('saved_scenarios.table.updated_ago.minutes', count: (age / 1.minute).floor)
    elsif age < 1.day
      t('saved_scenarios.table.updated_ago.hours', count: (age / 1.hour).floor)
    else
      l(time.to_date, format: '%-d %b %Y')
    end
  end
end
