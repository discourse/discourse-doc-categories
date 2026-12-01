# frozen_string_literal: true

module DocCategories
  class SidebarSetup
    def initialize(category, guardian)
      @category = category
      @guardian = guardian
    end

    def find_or_create_section(title)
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
        return existing, false if existing

        add_section(title, [])
        [roots.find_by!(title:), true]
      end
    rescue Service::Base::Failure => error
      reason = error.context["result.step.prepare_patch"]&.error
      raise Discourse::InvalidParameters.new(
              reason || I18n.t("doc_categories.errors.index_patch_failed"),
            )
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
