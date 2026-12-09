# frozen_string_literal: true

module DocCategories
  class FindOrCreateSection
    include Service::Base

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
      only_if(:section_found) { policy :section_has_room }
      only_if(:section_missing) do
        policy :sidebar_has_room
        step :create_section
      end
    end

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

    def section_found(section:)
      section.present?
    end

    def section_has_room(section:)
      section.sidebar_links.count < Index::MAX_LINKS_PER_SECTION
    end

    def section_missing(section:)
      section.nil?
    end

    def sidebar_has_room(category:)
      category.doc_categories_index.sidebar_sections.count < Index::MAX_SECTIONS
    end

    def create_section(category:, params:)
      context[:section] = category.doc_categories_index.append_root_section!(params.title)
    end
  end
end
