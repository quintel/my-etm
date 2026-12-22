module SidebarItem
  class Component < ApplicationComponent
    option :path
    option :title
    option :icon
    option :active, default: proc { false }
    option :item_count, default: proc { nil }

    def css_classes
      if @active
        "bg-blue-100 text-blue-700"
      else
        "text-stone-600 hover:bg-black/5"
      end
    end
  end
end
