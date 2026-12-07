# frozen_string_literal: true

module DocCategories
  class FindOrCreateSection
    include Service::Base

    options { attribute :publish_changes, :boolean, default: true }

    params do
      attribute :category_id, :integer
      attribute :title

      before_validation { self.title = title.strip if title.is_a?(String) }

      validates :category_id, presence: true
      validates :title, presence: true, length: { maximum: SidebarSection::MAX_TITLE_LENGTH }
      validate { errors.add(:title, :invalid) unless title.is_a?(String) }
    end

    transaction do
      model :category
      policy :can_edit_index, class_name: Policy::CanEditIndex
      policy :visual_index_active
      model :section, :find_root_section, optional: true
      step :check_capacity
      only_if(:section_missing) { step :create_section }
    end

    only_if(:should_publish) { step :publish_changes }

    private

    def fetch_category(params:)
      ::Category.lock.find_by(id: params.category_id)
    end

    def visual_index_active(category:)
      SiteSetting.doc_categories_enabled && category.doc_categories_visual_index_active?
    end

    def find_root_section(category:, params:)
      category
        .doc_categories_index
        .sidebar_sections
        .where(parent_section_id: nil)
        .find_by("LOWER(title) = LOWER(?)", params.title)
    end

    def check_capacity(category:, section:)
      if section
        if section.sidebar_links.count >= Index::MAX_LINKS_PER_SECTION
          fail!(I18n.t("doc_categories.errors.too_many_links", max: Index::MAX_LINKS_PER_SECTION))
        end
      elsif category.doc_categories_index.sidebar_sections.count >= Index::MAX_SECTIONS
        fail!(I18n.t("doc_categories.errors.too_many_sections", max: Index::MAX_SECTIONS))
      end
    end

    def section_missing(section:)
      section.nil?
    end

    def create_section(category:, params:)
      context[:section] = category.doc_categories_index.append_root_section!(params.title)
    end

    def should_publish(section:, options:)
      section.previously_new_record? && options.publish_changes
    end

    def publish_changes(category:)
      Action::PublishSidebarChanges.call(category_ids: [category.id])
    end
  end
end
