# frozen_string_literal: true

# name: discourse-doc-categories
# about: Migration notice for the bundled Documentation plugin.
# meta_topic_id: 322376
# authors: Discourse
# url: https://github.com/discourse/discourse-doc-categories

after_initialize do
  class ProblemCheck::DocumentationPluginBundled < ProblemCheck
    def call
      return no_problem unless Discourse.plugins_by_name.key?("documentation")

      problem
    end
  end

  register_problem_check ProblemCheck::DocumentationPluginBundled
end
