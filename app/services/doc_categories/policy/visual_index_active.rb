# frozen_string_literal: true

module DocCategories
  module Policy
    class VisualIndexActive < Service::PolicyBase
      def call
        SiteSetting.doc_categories_enabled && context.category.doc_categories_visual_index_active?
      end

      def reason
        I18n.t("doc_categories.errors.index_editor_unavailable")
      end
    end
  end
end
