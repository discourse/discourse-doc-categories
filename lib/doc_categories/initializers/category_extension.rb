# frozen_string_literal: true

module ::DocCategories
  module Initializers
    module CategoryExtension
      def self.prepended(base)
        base.has_one :doc_categories_index,
                     class_name: "DocCategories::Index",
                     foreign_key: :category_id,
                     dependent: :destroy
      end

      def doc_categories_visual_index_active?
        return false unless doc_categories_index&.mode_direct?
        !DocCategories::Categories::Types::Documentation.removed_from?(self)
      end
    end
  end
end
