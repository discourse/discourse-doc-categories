# frozen_string_literal: true

module DocCategories
  module EditTopicPlacement
    def self.prepended(controller)
      controller.around_action :save_doc_sidebar_placement,
                               only: :update,
                               if: -> do
                                 SiteSetting.doc_categories_enabled &&
                                   params.dig(:post, :doc_sidebar_placement)
                               end
    end

    private

    def save_doc_sidebar_placement
      raise Discourse::InvalidAccess unless guardian.is_admin?
      placement = params[:post][:doc_sidebar_placement]
      raise Discourse::InvalidParameters unless placement.is_a?(ActionController::Parameters)
      post = Post.find(params[:id])
      guardian.ensure_can_edit!(post)
      raise Discourse::InvalidParameters unless post.is_first_post?
      category = Category.find(placement.require(:category_id))
      if params[:post][:category_id].present? && params[:post][:category_id].to_i != category.id
        raise Discourse::InvalidParameters.new(:category_id)
      end
      category.with_lock do
        SidebarSetup.new(category, guardian).place_edited_topic(
          post.topic,
          from_section_id: placement[:from_section_id],
          section_id: placement[:section_id],
          new_section: placement[:new_section],
        )
        yield
        raise ActiveRecord::Rollback unless response.successful?
      end
    end
  end
end
