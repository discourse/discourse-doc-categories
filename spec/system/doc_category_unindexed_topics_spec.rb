# frozen_string_literal: true

RSpec.describe "Review unindexed documentation topics" do
  fab!(:admin)
  fab!(:category, :documentation_category)
  fab!(:indexed_topic) do
    Fabricate(:topic_with_op, category: category, title: "Getting started guide")
  end
  fab!(:missing_topic) do
    Fabricate(:topic_with_op, category: category, title: "Workspace security guide")
  end
  fab!(:subcategory) { Fabricate(:category_with_definition, parent_category: category) }
  fab!(:subcategory_topic) do
    Fabricate(:topic_with_op, category: subcategory, title: "API token recipe")
  end

  let(:editor) { PageObjects::Components::DocIndexEditor.new }

  before do
    SiteSetting.doc_categories_enabled = true
    SiteSetting.doc_categories_index_editor = true
    SiteSetting.enable_simplified_category_creation = true

    index = Fabricate(:doc_categories_index, category: category, index_topic_id: -1)
    section = index.sidebar_sections.create!(title: "Start here", position: 0)
    section.sidebar_links.create!(
      topic_id: indexed_topic.id,
      href: indexed_topic.relative_url,
      position: 0,
    )
    index
      .sidebar_sections
      .create!(title: "Reference", position: 1)
      .sidebar_links
      .create!(title: "External reference", href: "https://example.com/reference", position: 0)
    sign_in(admin)
  end

  it "previews adding all missing topics and waits for the category save" do
    editor.visit_doc_index_tab(category)
    click_button("Add all topics")
    within(".d-modal") do
      expect(page).to have_content(missing_topic.title)
      expect(page).to have_no_content(indexed_topic.title)
      click_button("Apply to editor")
    end
    expect(category.doc_categories_index.indexed_topic_ids).to contain_exactly(indexed_topic.id)
    editor.save_category
    expect(editor).to have_no_pending_changes
    expect(category.reload.doc_categories_index.indexed_topic_ids).to contain_exactly(
      indexed_topic.id,
      missing_topic.id,
    )
  end

  it "lets admins discard the view-based order or apply it to the draft" do
    index = category.reload.doc_categories_index
    index.sidebar_sections.last.sidebar_links.create!(
      topic: missing_topic,
      href: missing_topic.relative_url,
      position: 1,
    )
    missing_topic.update!(views: 500)
    editor.visit_doc_index_tab(category)
    click_button("Organize sidebar")
    click_button("Preview order by topic views")
    within(".d-modal") do
      expect(page).to have_css("li:first-child", text: "Reference")
      click_button("Cancel")
    end
    expect(editor).to have_no_pending_changes

    click_button("Organize sidebar")
    click_button("Preview order by topic views")
    click_button("Apply to editor")
    expect(index.sidebar_sections.first.title).to eq("Start here")
    editor.save_category
    expect(editor).to have_no_pending_changes
    expect(index.sidebar_sections.reload.pluck(:title)).to eq(["Reference", "Start here"])
  end

  context "with AI enabled", if: defined?(DiscourseAi::Completions::Llm) do
    fab!(:llm_model, :fake_model)

    before do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.ai_default_llm_model = llm_model.id
    end

    it "moves a bulk-imported topic into an existing section after review" do
      editor.visit_doc_index_tab(category)
      click_button("Add all topics")
      click_button("Apply to editor")
      editor.save_category
      expect(editor).to have_no_pending_changes

      click_button("Organize sidebar")
      click_button("Suggest topics for existing sections with AI")
      expect(page).to have_content("There are no suggested changes.")
      DiscourseAi::Completions::Llm.with_prepared_responses(
        [{ placements: [{ topic: missing_topic.id, section: 0 }] }.to_json],
      ) do
        within(".d-modal") do
          select "Topics in All topics", from: "Topics to organize"
          expect(page).to have_css("h3", text: "Start here")
          expect(page).to have_css("li", text: missing_topic.title)
          click_button("Apply to editor")
        end
      end
      index = category.reload.doc_categories_index
      expect(index.sidebar_sections.find_by!(title: "All topics").sidebar_links.sole.topic).to eq(
        missing_topic,
      )
      editor.save_category
      expect(editor).to have_no_pending_changes
      expect(index.sidebar_sections.find_by!(title: "All topics").sidebar_links).to be_empty
      expect(
        index.sidebar_sections.find_by!(title: "Start here").sidebar_links.pluck(:topic_id),
      ).to contain_exactly(indexed_topic.id, missing_topic.id)
    end

    it "suggests sections independently and lets the admin place topics into an unsaved section" do
      editor.visit_doc_index_tab(category)
      DiscourseAi::Completions::Llm.with_prepared_responses([{ sections: ["Security"] }.to_json]) do
        click_button("Organize sidebar")
        click_button("Suggest section names with AI")
        within(".d-modal") do
          expect(page).to have_content("Security")
          click_button("Apply to editor")
        end
      end
      expect(page).to have_content("Security")
      expect(category.doc_categories_index.indexed_topic_ids).to contain_exactly(indexed_topic.id)
      DiscourseAi::Completions::Llm.with_prepared_responses(
        [{ placements: [{ topic: missing_topic.id, section: 2 }] }.to_json],
      ) do
        click_button("Organize sidebar")
        click_button("Suggest topics for existing sections with AI")
        within(".d-modal") do
          expect(page).to have_content(missing_topic.title)
          click_button("Apply to editor")
        end
      end
      editor.save_category
      expect(editor).to have_no_pending_changes
      expect(
        category
          .reload
          .doc_categories_index
          .sidebar_sections
          .find_by!(title: "Security")
          .sidebar_links
          .pluck(:topic_id),
      ).to eq([missing_topic.id])
    end
  end

  context "when a private subcategory contains documentation topics" do
    fab!(:group)
    fab!(:private_subcategory) do
      Fabricate(:private_category, parent_category: category, group: group)
    end
    fab!(:private_topic) do
      Fabricate(:topic_with_op, category: private_subcategory, title: "Private integration guide")
    end

    it "excludes private topics from the bulk picker even for an admin" do
      editor.visit_doc_index_tab(category)
      find(".doc-category-index-editor__review-topics").click
      form = PageObjects::Components::FormKit.new(".doc-category-unindexed-topics .form-kit")
      form.field("include_subcategories").toggle

      expect(page).to have_css(
        ".doc-category-unindexed-topics [data-topic-id='#{subcategory_topic.id}']",
      )
      expect(page).to have_no_css(
        ".doc-category-unindexed-topics [data-topic-id='#{private_topic.id}']",
      )
    end

    it "blocks private topic IDs when adding and private topic URLs when replacing" do
      editor.visit_doc_index_tab(category)
      first(
        ".doc-category-index-editor__section-actions button",
        text: "Add topic",
        exact_text: true,
      ).click
      chooser =
        PageObjects::Components::SelectKit.new(
          ".doc-category-index-editor__inline-topic-chooser .topic-chooser",
        )
      chooser.expand
      chooser.search(private_topic.id.to_s)
      expect(page).to have_css(".doc-category-index-editor__inline-topic-chooser .no-content")

      chooser.search(missing_topic.id.to_s)
      chooser.select_row_by_value(missing_topic.id)
      expect(page).to have_css(".doc-category-index-editor__link-label", text: missing_topic.title)

      within find(".doc-category-index-editor__link-card", text: indexed_topic.title) do
        find(".doc-category-index-editor__edit-btn").click
      end
      find("button", text: "Replace topic", exact_text: true).click
      replacement =
        PageObjects::Components::SelectKit.new(
          ".doc-category-index-editor__swap-chooser .topic-chooser",
        )
      replacement.expand
      replacement.search(private_topic.relative_url)
      expect(page).to have_css(".doc-category-index-editor__swap-chooser .no-content")
      expect(page).to have_no_css(
        ".doc-category-index-editor__link-label",
        text: private_topic.title,
      )
    end
  end

  it "reviews truly missing topics without changing the draft on cancel" do
    editor.visit_doc_index_tab(category)

    expect(page).to have_css(".doc-category-index-editor__missing-topics", text: "1 topic")
    find(".doc-category-index-editor__review-topics").click

    expect(page).to have_css(".doc-category-unindexed-topics [data-topic-id='#{missing_topic.id}']")
    expect(page).to have_no_css(
      ".doc-category-unindexed-topics [data-topic-id='#{indexed_topic.id}']",
    )
    expect(page).to have_no_css(
      ".doc-category-unindexed-topics [data-topic-id='#{category.topic_id}']",
    )
    expect(page).to have_no_css(
      ".doc-category-unindexed-topics [data-topic-id='#{subcategory_topic.id}']",
    )

    find(".doc-category-unindexed-topics .d-modal-cancel").click

    expect(page).to have_no_css(".doc-category-unindexed-topics")
    expect(editor).to have_no_pending_changes
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: indexed_topic.title,
      count: 1,
    )
  end

  it "adds reviewed topics to the draft, updates the count, and supports undo" do
    editor.visit_doc_index_tab(category)
    find(".doc-category-index-editor__review-topics").click
    PageObjects::Components::FormKit
      .new(".doc-category-unindexed-topics .form-kit")
      .field("topic_#{missing_topic.id}")
      .check
    find(".doc-category-unindexed-topics__add").click

    expect(page).to have_no_css(".doc-category-unindexed-topics")
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: missing_topic.title,
      count: 1,
    )
    expect(page).to have_no_css(".doc-category-index-editor__link.--duplicate")
    expect(page).to have_no_css(".doc-category-index-editor__missing-topics", text: "1 topic")

    find(".doc-category-index-editor__undo-add").click

    expect(page).to have_no_css(".doc-category-index-editor__link-label", text: missing_topic.title)
    expect(page).to have_css(".doc-category-index-editor__missing-topics", text: "1 topic")
  end

  it "reviews missing topics from a section without duplicating other sections" do
    editor.visit_doc_index_tab(category)
    within all(".doc-category-index-editor__section").last do
      find(".d-combo-button-menu").click
    end
    find(
      "button",
      text:
        I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.add_missing_topics"),
      exact_text: true,
    ).click

    expect(page).to have_css(".doc-category-unindexed-topics [data-topic-id='#{missing_topic.id}']")
    expect(page).to have_no_css(
      ".doc-category-unindexed-topics [data-topic-id='#{indexed_topic.id}']",
    )
    expect(
      find(".doc-category-unindexed-topics select").find("option", text: "Reference"),
    ).to be_selected
    PageObjects::Components::FormKit
      .new(".doc-category-unindexed-topics .form-kit")
      .field("topic_#{missing_topic.id}")
      .check
    find(".doc-category-unindexed-topics__add").click

    within all(".doc-category-index-editor__section").last do
      expect(page).to have_css(".doc-category-index-editor__link-label", text: missing_topic.title)
    end
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: indexed_topic.title,
      count: 1,
    )
    expect(page).to have_no_css(".doc-category-index-editor__link.--duplicate")
  end

  it "keeps the advisory and review available with a long external draft link" do
    editor.visit_doc_index_tab(category)
    editor.add_manual_link(
      title: "Tracked external reference",
      url: "https://example.com/?tracking=#{"x" * 2200}",
    )

    expect(page).to have_css(".doc-category-index-editor__missing-topics", text: "1 topic")
    find(".doc-category-index-editor__review-topics").click

    expect(page).to have_css(".doc-category-unindexed-topics [data-topic-id='#{missing_topic.id}']")
    expect(page).to have_no_css(".doc-category-unindexed-topics .alert-error")
  end

  it "can create a new destination without changing existing sections" do
    editor.visit_doc_index_tab(category)
    find(".doc-category-index-editor__review-topics").click
    form = PageObjects::Components::FormKit.new(".doc-category-unindexed-topics .form-kit")
    form.field("section_id").select("new")
    form.field("topic_#{missing_topic.id}").check
    find(".doc-category-unindexed-topics__add").click

    expect(editor).to have_section_title(
      I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.all_topics_section"),
    )
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: indexed_topic.title,
      count: 1,
    )
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: missing_topic.title,
      count: 1,
    )
    editor.save_category
    expect(editor).to have_no_pending_changes

    page.refresh

    expect(editor).to have_section_title("Start here")
    expect(editor).to have_section_title("Reference")
    expect(editor).to have_section_title(
      I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.all_topics_section"),
    )
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: missing_topic.title,
      count: 1,
    )
  end

  it "includes subcategories on request and persists additions only after saving the category" do
    editor.visit_doc_index_tab(category)
    find(".doc-category-index-editor__review-topics").click
    form = PageObjects::Components::FormKit.new(".doc-category-unindexed-topics .form-kit")
    form.field("include_subcategories").toggle

    expect(page).to have_css(
      ".doc-category-unindexed-topics [data-topic-id='#{subcategory_topic.id}']",
    )
    form.field("topic_#{subcategory_topic.id}").check
    find(".doc-category-unindexed-topics__add").click
    expect(DocCategories::SidebarLink.exists?(topic_id: subcategory_topic.id)).to eq(false)

    editor.save_category
    expect(editor).to have_no_pending_changes

    page.refresh

    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: subcategory_topic.title,
      count: 1,
    )
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: indexed_topic.title,
      count: 1,
    )
  end
end
