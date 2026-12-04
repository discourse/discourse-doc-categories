# frozen_string_literal: true

module DocCategories
  class SidebarSetup
    def initialize(category, guardian)
      @category = category
      @guardian = guardian
    end

    def find_or_create_section(title, topic_ids: [])
      unless title.is_a?(String) && title.strip.size.between?(1, SidebarSection::MAX_TITLE_LENGTH)
        raise Discourse::InvalidParameters.new(:title)
      end
      title = title.strip
      @category.with_lock do
        raise Discourse::InvalidAccess unless @guardian.is_admin? && @guardian.can_see?(@category)
        index = @category.doc_categories_index
        unless index&.mode_direct?
          raise Discourse::InvalidParameters.new(
                  I18n.t("doc_categories.errors.index_editor_unavailable"),
                )
        end
        roots = index.sidebar_sections.where(parent_section_id: nil)
        existing = roots.where("LOWER(title) = LOWER(?)", title).first
        if existing && existing.sidebar_links.size >= Index::MAX_LINKS_PER_SECTION
          raise Discourse::InvalidParameters.new(
                  I18n.t("doc_categories.errors.too_many_links", max: Index::MAX_LINKS_PER_SECTION),
                )
        end
        return existing, false if existing

        add_section(title, topic_ids)
        [roots.find_by!(title:), true]
      end
    rescue Service::Base::Failure => error
      reason = error.context["result.step.prepare_patch"]&.error
      raise Discourse::InvalidParameters.new(
              reason || I18n.t("doc_categories.errors.index_patch_failed"),
            )
    end

    # The post update owns the category lock so a rejected edit also rolls back its placement.
    def place_edited_topic(topic, from_section_id:, section_id:, new_section:)
      raise Discourse::InvalidAccess unless @guardian.is_admin? && @guardian.can_see?(@category)
      index = @category.doc_categories_index
      unless index&.mode_direct? && topic.category_id == @category.id &&
               TopicEligibility.visible_topics(@category.id, @guardian).exists?(id: topic.id)
        raise Discourse::InvalidParameters.new(
                I18n.t("doc_categories.errors.index_editor_unavailable"),
              )
      end
      if (new_section.present? && section_id.present?) ||
           [from_section_id, section_id].any? { |id|
             id.present? && !/\A[1-9]\d*\z/.match?(id.to_s)
           }
        raise Discourse::InvalidParameters.new(:doc_sidebar_placement)
      end

      links =
        SidebarLink
          .where(sidebar_section: index.sidebar_sections.reorder(nil))
          .targeting_topics([topic.id])
          .order(:position)
          .to_a
      source = links.find { |link| link.sidebar_section_id.to_s == from_section_id.to_s }
      destination =
        if new_section.present?
          find_or_create_section(new_section).first
        elsif section_id.present?
          index.sidebar_sections.find(section_id)
        end
      existing = destination && links.find { |link| link.sidebar_section_id == destination.id }
      return if existing && (!source || source == existing)
      return if !destination && links.empty?
      if !source && (from_section_id.present? || links.any?)
        raise Discourse::InvalidParameters.new(I18n.t("doc_categories.errors.index_patch_conflict"))
      end

      if destination && !existing
        append_link(source || SidebarLink.new(topic:, href: topic.relative_url), destination)
      else
        source.destroy!
      end
      Action::PublishSidebarChanges.call(category_ids: [@category.id])
    end

    # Called inside Documentation.configure_category's category lock and transaction.
    def apply(titles:, add_topics:)
      index = @category.reload.doc_categories_index
      raise Discourse::InvalidAccess unless index&.mode_direct?
      unless titles.nil? || titles.is_a?(String)
        raise Discourse::InvalidParameters.new(:doc_initial_sections)
      end

      names = titles.to_s.lines.map(&:strip).reject(&:empty?).uniq
      existing = index.sidebar_sections.pluck(:title).to_set
      names.reject! { |name| existing.include?(name) }
      topics =
        if add_topics
          TopicCandidatesQuery.new(
            user: @guardian.user,
            category: @category,
            excluded_topic_ids: index.indexed_topic_ids,
          ).scope
        end
      slots = Index::MAX_SECTIONS - index.sidebar_sections.size - names.size
      if slots.negative? || (topics && topics.count > slots * Index::MAX_LINKS_PER_SECTION)
        raise Discourse::InvalidParameters.new(
                I18n.t("doc_categories.errors.too_many_sections", max: Index::MAX_SECTIONS),
              )
      end
      if names.any? { |name| name.size > SidebarSection::MAX_TITLE_LENGTH }
        raise Discourse::InvalidParameters.new(:doc_initial_sections)
      end
      names.each { |title| add_section(title, []) }
      return unless topics

      used = existing.merge(names)
      base = I18n.t("doc_categories.all_topics")
      number = 0
      topics
        .pluck(:id)
        .each_slice(Index::MAX_LINKS_PER_SECTION) do |ids|
          begin
            number += 1
            title =
              number == 1 ? base : I18n.t("doc_categories.numbered_section", title: base, number:)
          end while used.include?(title)
          add_section(title, ids)
        end
    end

    private

    def append_link(link, section)
      if section.sidebar_links.count >= Index::MAX_LINKS_PER_SECTION
        raise Discourse::InvalidParameters.new(
                I18n.t("doc_categories.errors.too_many_links", max: Index::MAX_LINKS_PER_SECTION),
              )
      end
      last_link = section.sidebar_links.maximum(:position)
      last_section =
        section.index.sidebar_sections.where(parent_section: section).maximum(:position)
      position = ([last_link, last_section].compact.max || -1) + 1
      link.update!(sidebar_section: section, position:, auto_indexed: false)
    end

    def add_section(title, topic_ids)
      IndexPatcher.call!(
        guardian: @guardian,
        params: {
          category_id: @category.id,
          operation: "add_section",
          title:,
          topic_ids:,
        },
      )
    end
  end
end
