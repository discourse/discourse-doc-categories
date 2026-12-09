# frozen_string_literal: true

module DocCategories
  class PlaceTopic
    include Service::Base

    params do
      attribute :category_id, :integer
      attribute :from_section_id
      attribute :section_id
      attribute :new_section

      validates :category_id, presence: true
      validates :from_section_id, :section_id, format: { with: /\A[1-9]\d*\z/ }, allow_blank: true
      validate { errors.add(:section_id, :invalid) if section_id.present? && new_section.present? }
    end

    transaction do
      model :category
      policy :can_edit_index, class_name: Policy::CanEditIndex
      policy :category_matches
      policy :topic_eligible
      only_if(:existing_section_requested) { model :destination }
      only_if(:new_section_requested) { step :resolve_root_section }
      step :place_link
    end

    only_if(:placement_changed) { step :publish_changes }

    private

    def fetch_category(params:)
      ::Category.lock.find_by(id: params.category_id)
    end

    def category_matches(topic:, category:, destination_category_id:)
      destination_category_id == category.id &&
        (topic.category_id == category.id || !topic.is_category_topic?)
    end

    def topic_eligible(topic:, category:, guardian:)
      SiteSetting.doc_categories_enabled && category.doc_categories_visual_index_active? &&
        TopicEligibility.visible_topics(topic.category_id, guardian).exists?(id: topic.id)
    end

    def existing_section_requested(params:)
      params.section_id.present?
    end

    def fetch_destination(category:, params:)
      category.doc_categories_index.sidebar_sections.find_by(id: params.section_id)
    end

    def new_section_requested(params:)
      params.new_section.present?
    end

    def resolve_root_section(category:, guardian:, params:)
      FindOrCreateSection.call(
        params: {
          category_id: category.id,
          title: params.new_section,
        },
        guardian:,
      ) do
        on_success { |section:| context[:destination] = section }
        on_failed_contract { |contract| fail!(contract.errors.attribute_names.first) }
        on_failed_policy(:section_has_room) do
          fail!(I18n.t("doc_categories.errors.too_many_links", max: Index::MAX_LINKS_PER_SECTION))
        end
        on_failed_policy(:sidebar_has_room) do
          fail!(I18n.t("doc_categories.errors.too_many_sections", max: Index::MAX_SECTIONS))
        end
        on_failure { fail!(I18n.t("doc_categories.errors.index_editor_unavailable")) }
      end
    end

    def place_link(topic:, category:, params:)
      index = category.doc_categories_index
      links =
        SidebarLink
          .where(sidebar_section: index.sidebar_sections.reorder(nil))
          .targeting_topics([topic.id])
          .order(:position)
          .to_a
      source = links.find { |link| link.sidebar_section_id.to_s == params.from_section_id.to_s }
      destination = context[:destination]
      existing = destination && links.find { |link| link.sidebar_section_id == destination.id }

      return if existing && (!source || source == existing)
      return if !destination && links.empty?
      if !source && (params.from_section_id.present? || links.any?)
        fail!(I18n.t("doc_categories.errors.index_patch_conflict"))
      end

      if destination && !existing
        if destination.sidebar_links.count >= Index::MAX_LINKS_PER_SECTION
          fail!(I18n.t("doc_categories.errors.too_many_links", max: Index::MAX_LINKS_PER_SECTION))
        end
        link = source || SidebarLink.new(topic:, href: topic.relative_url)
        link.update!(
          sidebar_section: destination,
          position: destination.next_item_position,
          auto_indexed: false,
        )
      else
        source.destroy!
      end
      context[:changed] = true
    end

    def placement_changed
      context[:changed]
    end

    def publish_changes(category:)
      Action::PublishSidebarChanges.call(category_ids: [category.id])
    end
  end
end
