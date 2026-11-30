# frozen_string_literal: true

module DocCategories
  module Initializers
    class PlaceNewTopic < Initializer
      module TopicPlacement
        attr_accessor :doc_sidebar_placement
      end

      def apply
        plugin.add_permitted_post_create_param(:doc_sidebar_section_id)
        plugin.add_permitted_post_create_param(:doc_sidebar_new_section)

        plugin.on(:before_create_topic) do |topic, creator|
          section_id, title =
            creator.opts.values_at(:doc_sidebar_section_id, :doc_sidebar_new_section)
          next if section_id.blank? && title.blank?
          guardian = creator.guardian
          unless guardian.is_admin? && guardian.can_see?(topic.category)
            raise Discourse::InvalidAccess
          end
          if !topic.visible? || topic.archetype != Archetype.default ||
               ActiveModel::Type::Boolean.new.cast(creator.opts[:shared_draft]) ||
               !::Category.lock.find(topic.category_id).doc_categories_index&.mode_direct?
            raise Discourse::InvalidParameters.new(
                    I18n.t("doc_categories.errors.index_editor_unavailable"),
                  )
          end
          destination =
            if section_id.present? && title.blank?
              { operation: "add_topic_links", section_id: }
            elsif title.present? && section_id.blank?
              { operation: "add_section", title: }
            else
              raise Discourse::InvalidParameters.new(:doc_sidebar_section_id)
            end
          topic.doc_sidebar_placement = [guardian, destination]
        end

        # Place the link in the topic creation transaction so a stale destination
        # leaves the composer draft available for another choice.
        plugin.add_model_callback(:topic, :after_create) do
          next unless doc_sidebar_placement
          guardian, destination = doc_sidebar_placement
          result =
            IndexPatcher.call(guardian:, params: destination.merge(category_id:, topic_ids: [id]))
          if result.failure?
            error = result["result.step.prepare_patch"]&.error
            raise Discourse::InvalidParameters.new(
                    error || I18n.t("doc_categories.errors.index_patch_failed"),
                  )
          end
        end
      end
    end
  end
end
