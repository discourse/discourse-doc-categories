# frozen_string_literal: true

RSpec.describe "Documentation sidebar organization" do
  fab!(:admin)
  fab!(:category, :category_with_definition)
  fab!(:topic) { Fabricate(:topic_with_op, category:) }

  before do
    SiteSetting.doc_categories_enabled = true
    SiteSetting.doc_categories_index_editor = true
    sign_in(admin)
  end

  it "saves optional empty sections on category creation" do
    post "/categories.json",
         params: {
           name: "Product guides",
           color: "0088CC",
           category_type: "documentation",
           category_type_settings: {
             doc_initial_sections: "Setup\nReference",
           },
         }
    expect(response).to be_successful
    expect(
      Category.find_by!(name: "Product guides").doc_categories_index.sidebar_structure.pluck(:text),
    ).to eq(%w[Setup Reference])
  end

  it "adds eligible topics once when converting a category" do
    Fabricate(:topic, category:, visible: false)
    params = {
      category_types: %w[discussion documentation],
      doc_index_topic_id: nil,
      category_type_settings: {
        doc_include_topics: true,
      },
    }
    2.times do
      put "/categories/#{category.id}.json", params: params
      expect(response).to be_successful
    end
    expect(category.reload.doc_categories_index.sidebar_sections.size).to eq(1)
    expect(category.doc_categories_index.indexed_topic_ids).to eq([topic.id])
  end

  it "keeps the original category when its topics exceed the sidebar capacity" do
    stub_const(DocCategories::Index, :MAX_SECTIONS, 0) do
      put "/categories/#{category.id}.json",
          params: {
            category_types: %w[discussion documentation],
            category_type_settings: {
              doc_include_topics: true,
            },
          }
    end
    expect(response.status).to eq(400)
    expect(category.reload.doc_categories_index).to be_nil
    expect(category.category_types).not_to include(:documentation)
  end

  context "when publishing" do
    fab!(:index) { Fabricate(:doc_categories_index, category:, index_topic_id: -1) }
    fab!(:section) { Fabricate(:doc_categories_sidebar_section, index:) }
    let(:params) do
      {
        title: "How to install the software",
        raw: "Step by step instructions for installing the software.",
        category: category.id,
      }
    end

    it "adds the new topic to the selected section" do
      post "/posts.json", params: params.merge(doc_sidebar_section_id: section.id)
      expect(response).to be_successful
      expect(section.sidebar_links.pluck(:topic_id)).to eq([response.parsed_body.fetch("topic_id")])
    end

    it "creates a section with the topic atomically" do
      post "/posts.json", params: params.merge(doc_sidebar_new_section: "Installation")
      expect(response).to be_successful
      expect(
        index.sidebar_sections.find_by!(title: "Installation").sidebar_links.pluck(:topic_id),
      ).to eq([response.parsed_body.fetch("topic_id")])
    end

    it "keeps the topic unpublished if its section disappeared" do
      expect {
        post "/posts.json", params: params.merge(doc_sidebar_section_id: 999_999)
      }.not_to change(Topic, :count)
      expect(response).to have_http_status(:bad_request)
    end

    it "reuses a root section created after the composer opened" do
      expect {
        post "/posts.json", params: params.merge(doc_sidebar_new_section: section.title.upcase)
      }.not_to change(index.sidebar_sections, :count)
      expect(response).to be_successful
      expect(section.sidebar_links.pluck(:topic_id)).to eq([response.parsed_body.fetch("topic_id")])
    end

    it "lets a member publish for later review and reserves placement for admins" do
      sign_in(Fabricate(:trust_level_2))
      post "/posts.json", params: params.merge(doc_sidebar_section_id: section.id)
      expect(response).to have_http_status(:forbidden), response.body
      post "/posts.json", params: params
      expect(response).to be_successful
      expect(section.sidebar_links).to be_empty
    end
  end

  context "when editing a topic's sidebar placement" do
    fab!(:index) { Fabricate(:doc_categories_index, category:, index_topic_id: -1) }
    fab!(:section) { Fabricate(:doc_categories_sidebar_section, index:) }
    let(:path) { "/posts/#{topic.first_post.id}.json" }
    let(:placement) { { category_id: category.id, new_section: "New guides" } }

    it "waits for a successful edit before committing a new section and can clear it" do
      expect {
        put path, params: { post: { raw: "x", doc_sidebar_placement: placement } }
      }.not_to change(index.sidebar_sections, :count)
      expect(response.status).to eq(422)
      put path, params: { post: { raw: topic.first_post.raw, doc_sidebar_placement: placement } }
      expect(response).to be_successful
      created = index.sidebar_sections.find_by!(title: "New guides")
      expect(created.sidebar_links.pluck(:topic_id)).to eq([topic.id])
      put path,
          params: {
            post: {
              raw: topic.first_post.raw,
              doc_sidebar_placement: {
                category_id: category.id,
                from_section_id: created.id,
              },
            },
          }
      expect(response).to be_successful
      expect(created.sidebar_links.reload).to be_empty
    end

    it "rejects edits from non-admins and preserves a concurrent placement" do
      link = Fabricate(:doc_categories_sidebar_link, sidebar_section: section, topic:)
      put path, params: { post: { raw: topic.first_post.raw, doc_sidebar_placement: placement } }
      expect(response).to have_http_status(:bad_request)
      expect(link.reload.sidebar_section_id).to eq(section.id)
      sign_in(topic.user)
      put path, params: { post: { raw: topic.first_post.raw, doc_sidebar_placement: placement } }
      expect(response).to have_http_status(:forbidden)
      expect(index.sidebar_sections.pluck(:id)).to eq([section.id])
    end
  end

  it "only returns view counts for eligible topics" do
    other = Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))
    post "/doc-categories/indexes/#{category.id}/topic_views.json",
         params: {
           topic_ids: [topic.id, other.id],
         },
         as: :json
    expect(response.parsed_body.fetch("views")).to eq(topic.id.to_s => topic.views)
  end
end
