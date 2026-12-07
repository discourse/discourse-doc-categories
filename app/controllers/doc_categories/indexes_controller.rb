# frozen_string_literal: true

module ::DocCategories
  class IndexesController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    before_action :ensure_admin
    before_action :ensure_category_visible
    before_action :ensure_index_editor_enabled

    def unindexed_topics
      DocCategories::UnindexedTopicsList.call(service_params) do
        on_success do |topics:, total_count:, params:|
          render json: {
                   topics:
                     ActiveModel::ArraySerializer.new(
                       topics,
                       each_serializer: DocCategories::UnindexedTopicSerializer,
                       root: false,
                     ).as_json,
                   total_count: total_count,
                   page: params.page.to_i,
                   per_page: DocCategories::UnindexedTopicsList::PAGE_SIZE,
                 }
        end
        on_failed_contract do |contract|
          raise Discourse::InvalidParameters.new(contract.errors.attribute_names.first)
        end
        on_model_not_found(:category) { raise Discourse::NotFound }
        on_failed_policy(:can_list_topics) { raise Discourse::InvalidAccess }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def create_section
      section, created =
        SidebarSetup.new(@category, guardian).find_or_create_section(params.require(:title))
      data =
        if created
          SidebarSectionSerializer.new(section, root: false, links: [], children: []).as_json
        else
          section
            .index
            .sidebar_structure(include_empty: true)
            .find { |entry| entry[:id] == section.id }
        end
      raise Discourse::NotFound unless data
      render json: { section: data }, status: created ? :created : :ok
    end

    def topic_views
      views =
        TopicEligibility
          .visible_topics(@category.id, guardian)
          .where(id: topic_ids)
          .pluck(:id, :views)
          .to_h
      render json: { views: }
    end

    def update
      DocCategories::IndexSaver.call(service_params) do
        on_success do |index_structure:|
          render json: success_json.merge(index_structure: index_structure)
        end
        on_model_not_found(:category) { raise Discourse::NotFound }
        on_failed_policy(:not_topic_managed) do
          raise Discourse::InvalidAccess.new(
                  "index managed by a topic",
                  nil,
                  custom_message: "doc_categories.errors.index_topic_managed",
                )
        end
        on_failed_step(:parse_and_validate_sections) do |step|
          render json: failed_json.merge(errors: [step.error]), status: :bad_request
        end
        on_failed_step(:validate_topic_visibility) do |step|
          render json: failed_json.merge(errors: [step.error]), status: :unprocessable_entity
        end
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    private

    def topic_ids
      ids = params[:topic_ids]
      unless ids.is_a?(Array) && ids.size <= UnindexedTopicsList::MAX_EXCLUDED_TOPICS &&
               ids.all? { |id| id.is_a?(Integer) && id.positive? && id.bit_length <= 63 }
        raise Discourse::InvalidParameters.new(:topic_ids)
      end
      ids
    end

    def ensure_category_visible
      @category = ::Category.find_by(id: params[:category_id])
      raise Discourse::NotFound if !guardian.can_see_category?(@category)
    end

    def ensure_index_editor_enabled
      return if SiteSetting.doc_categories_index_editor

      # Allow edits to categories already in direct mode
      raise Discourse::InvalidAccess if !@category.doc_categories_index&.mode_direct?
    end
  end
end
