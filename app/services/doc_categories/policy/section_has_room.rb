# frozen_string_literal: true

module DocCategories
  module Policy
    class SectionHasRoom < Service::PolicyBase
      def call
        context.section.sidebar_links.count < Index::MAX_LINKS_PER_SECTION
      end

      def reason
        I18n.t("doc_categories.errors.too_many_links", max: Index::MAX_LINKS_PER_SECTION)
      end
    end
  end
end
