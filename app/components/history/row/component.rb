module History::Row
  class Component < ViewComponent::Base
    include Turbo::FramesHelper
    include ButtonHelper

    def initialize(historical_version:, tag:, update_path:, restore_path:, can_edit: false, can_restore: false, restorable: true)
      @historical_version = historical_version
      @tag = tag
      @update_path = update_path
      @restore_path = restore_path
      @can_edit = can_edit
      @can_restore = can_restore
      @restorable = restorable
    end

    def description
      @historical_version.description.presence || t("history.empty_message")
    end
  end
end
