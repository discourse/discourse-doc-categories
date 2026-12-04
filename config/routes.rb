# frozen_string_literal: true

DocCategories::Engine.routes.draw do
  scope GlobalSetting.docs_path do
    get "/" => "docs_legacy#redirect_url", :constraints => ::DocCategories::DocsLegacyConstraint.new
    get ".json" => "docs_legacy#redirect_url",
        :constraints => ::DocCategories::DocsLegacyConstraint.new
  end

  get "knowledge-explorer" => "docs_legacy#redirect_url",
      :constraints => ::DocCategories::DocsLegacyConstraint.new

  post "/doc-categories/indexes/:category_id/unindexed_topics" => "indexes#unindexed_topics"
  post "/doc-categories/indexes/:category_id/suggestions" => "indexes#suggestions"
  post "/doc-categories/indexes/:category_id/topic_views" => "indexes#topic_views"
  post "/doc-categories/indexes/:category_id/sections" => "indexes#create_section"
  put "/doc-categories/indexes/:category_id" => "indexes#update"
end

Discourse::Application.routes.draw { mount ::DocCategories::Engine, at: "/" }
