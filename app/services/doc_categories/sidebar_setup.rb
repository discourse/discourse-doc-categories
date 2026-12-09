# frozen_string_literal: true

module DocCategories
  # Runs when an admin turns a category into a Documentation category and chooses to add its
  # existing topics. It grabs every eligible topic that isn't in the sidebar yet and puts them
  # into an "All topics" section, spilling over into "All topics (2)" and so on when one section
  # can't hold them all. If they won't fit in the sidebar at all we fail, rather than adding
  # half of them and leaving the admin to work out which ones are missing.
  class SidebarSetup
    include Service::Base

    options { attribute :publish_changes, :boolean, default: true }

    params do
      attribute :category_id, :integer
      attribute :doc_include_topics, :boolean, default: false

      validates :category_id, presence: true
    end

    transaction do
      model :category
      policy :can_edit_index, class_name: Policy::CanEditIndex
      policy :visual_index_active
      step :plan_sections
      step :create_sections
    end

    only_if(:should_publish) { step :publish_changes }

    private

    def fetch_category(params:)
      ::Category.lock.find_by(id: params.category_id)
    end

    def visual_index_active(category:)
      SiteSetting.doc_categories_enabled && category.doc_categories_visual_index_active?
    end

    def plan_sections(category:, guardian:, params:)
      index = category.doc_categories_index
      existing = index.sidebar_sections.pluck(:title)
      sections = {}
      slots = Index::MAX_SECTIONS - existing.size
      topics =
        if slots >= 0 && params.doc_include_topics
          TopicCandidatesQuery
            .new(user: guardian.user, category:, excluded_topic_ids: index.indexed_topic_ids)
            .scope
            .limit(slots * Index::MAX_LINKS_PER_SECTION + 1)
            .to_a
        else
          []
        end
      if slots.negative? || topics.size > slots * Index::MAX_LINKS_PER_SECTION
        fail!(I18n.t("doc_categories.errors.too_many_sections", max: Index::MAX_SECTIONS))
      end

      titles = all_topics_titles
      topics.each_slice(Index::MAX_LINKS_PER_SECTION) do |batch|
        title = titles.next
        title = titles.next while existing.include?(title)
        sections[title] = batch
      end
      context[:sections] = sections
    end

    def all_topics_titles
      base = I18n.t("doc_categories.all_topics")
      1.step.lazy.map do |number|
        number == 1 ? base : I18n.t("doc_categories.numbered_section", title: base, number:)
      end
    end

    def create_sections(category:, sections:)
      sections.each do |title, topics|
        section = category.doc_categories_index.append_root_section!(title)
        section.append_topics!(topics, position: 0)
      end
    end

    def should_publish(sections:, options:)
      sections.present? && options.publish_changes
    end

    def publish_changes(category:)
      Action::PublishSidebarChanges.call(category_ids: [category.id])
    end
  end
end
