# frozen_string_literal: true

module DocCategories
  module Policy
    class CanEditIndex < Service::PolicyBase
      def call
        guardian.is_admin? && guardian.can_see?(context.category)
      end

      def reason
        I18n.t("doc_categories.errors.index_admin_required")
      end
    end
  end
end
