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

  it "updates the topic URL and title together and saves the selection" do
    with_search_indexer_enabled do
      SearchIndexer.index(missing_topic, force: true)
      SearchIndexer.index(missing_topic.first_post, force: true)
    end
    editor.visit_doc_index_tab(category)
    editor.edit_link(indexed_topic.title)
    title = find(".doc-category-index-editor__link-title")
    title.fill_in(with: "Custom sidebar title")
    topic_field = ".doc-category-index-editor__link-edit-row .topic-chooser"
    picker = PageObjects::Components::SelectKit.new(topic_field)
    expect(page).to have_css("#{topic_field} .selected-name", text: indexed_topic.relative_url)
    picker.expand
    picker.search(missing_topic.title)
    picker.select_row_by_value(missing_topic.id)

    expect(title.value).to eq(missing_topic.title)
    expect(page).to have_css("#{topic_field} .selected-name", text: missing_topic.relative_url)
    editor.save_category
    expect(editor).to have_no_pending_changes
    page.refresh
    editor.edit_link(missing_topic.title)
    expect(page).to have_css("#{topic_field} .selected-name", text: missing_topic.relative_url)
    expect(page).to have_field(with: missing_topic.title)
  end

  it "previews adding all missing topics and waits for the category save" do
    editor.visit_doc_index_tab(category)
    click_button("Add all topics")
    within(".d-modal") do
      expect(page).to have_css("h3", exact_text: "All topics (new section)")
      expect(page).to have_content(missing_topic.title)
      expect(page).to have_no_content(indexed_topic.title)
      click_button("Apply to editor")
    end
    expect(editor).to have_section_title("All topics")
    expect(category.doc_categories_index.indexed_topic_ids).to contain_exactly(indexed_topic.id)
    editor.save_category
    expect(editor).to have_no_pending_changes
    expect(category.reload.doc_categories_index.indexed_topic_ids).to contain_exactly(
      indexed_topic.id,
      missing_topic.id,
    )
  end

  it "explains when linked topics have zero views or no counts are available" do
    editor.visit_doc_index_tab(category)
    click_button("Auto organize…")
    click_button("Order topics by view count")
    within(".d-modal") do
      expect(page).to have_content("The topics in this sidebar have no recorded views yet.")
      expect(page).to have_no_button("Apply to editor")
      click_button("Cancel")
    end

    click_button("Remove #{indexed_topic.title}")
    click_button("Auto organize…")
    click_button("Order topics by view count")
    within(".d-modal") do
      expect(page).to have_content("This sidebar has no topic links with available view counts.")
      expect(page).to have_no_button("Apply to editor")
    end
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
    click_button("Auto organize…")
    click_button("Order topics by view count")
    within(".d-modal") do
      expect(page).to have_css("li:first-child", text: "Reference")
      click_button("Cancel")
    end
    expect(editor).to have_no_pending_changes

    click_button("Auto organize…")
    click_button("Order topics by view count")
    click_button("Apply to editor")
    expect(index.sidebar_sections.first.title).to eq("Start here")
    editor.save_category
    expect(editor).to have_no_pending_changes
    expect(index.sidebar_sections.reload.pluck(:title)).to eq(["Reference", "Start here"])

    click_button("Auto organize…")
    click_button("Order topics by view count")
    within(".d-modal") do
      expect(page).to have_content("The sidebar is already ordered by topic views.")
      expect(page).to have_no_button("Apply to editor")
    end
  end

  context "with AI enabled", if: defined?(DiscourseAi::Completions::Llm) do
    fab!(:llm_model, :fake_model)

    before do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.ai_default_llm_model = llm_model.id
    end

    def preview_topics_for_new_sections
      editor.visit_doc_index_tab(category)
      DiscourseAi::Completions::Llm.with_prepared_responses(
        [
          { sections: ["Security"] }.to_json,
          { placements: [{ topic: missing_topic.id, section: 0 }] }.to_json,
        ],
      ) do
        click_button("Auto organize…")
        click_button("AI section suggestions")
        within(".d-modal") { click_button("Add sections and suggest topics") }
        expect(page).to have_css(".d-modal__title", text: "AI topic placement for new sections")
        within(".d-modal") do
          expect(page).to have_css("h3", exact_text: "Security")
          expect(page).to have_css("li", exact_text: missing_topic.title)
        end
      end
    end

    it "continues directly from new sections to topic placements and saves both together" do
      preview_topics_for_new_sections
      within(".d-modal") { click_button("Apply to editor") }
      expect(editor).to have_link_in_section(missing_topic.title, "Security")
      expect(category.doc_categories_index.sidebar_sections.where(title: "Security")).not_to exist
      editor.save_category
      expect(editor).to have_no_pending_changes
      section = category.doc_categories_index.sidebar_sections.find_by!(title: "Security")
      expect(section.sidebar_links.sole.topic).to eq(missing_topic)
    end

    it "keeps the new sections in the draft when the admin cancels topic placement" do
      preview_topics_for_new_sections
      within(".d-modal") { click_button("Cancel") }
      expect(editor).to have_section_order(["Start here", "Reference", "Security"])
      expect(editor).to have_links_in_section("Security", count: 0)
      expect(editor).to have_pending_changes
      expect(category.doc_categories_index.sidebar_sections.where(title: "Security")).not_to exist
    end

    it "moves a bulk-imported topic into an existing section after review" do
      editor.visit_doc_index_tab(category)
      click_button("Add all topics")
      click_button("Apply to editor")
      editor.save_category
      expect(editor).to have_no_pending_changes

      click_button("Auto organize…")
      click_button("AI topic placement")
      expect(page).to have_select("Topics to organize", with_options: ["Topics in All topics"])
      expect(page).to have_no_select(
        "Topics to organize",
        with_options: ["Topics missing from the sidebar"],
      )
      expect(page).to have_no_select("Topics to organize", with_options: ["Topics in Reference"])
      DiscourseAi::Completions::Llm.with_prepared_responses(
        [
          { placements: [] }.to_json,
          { placements: [{ topic: missing_topic.id, section: 0 }] }.to_json,
        ],
      ) do |_, _, prompts|
        within(".d-modal") do
          select "Topics in Start here", from: "Topics to organize"
          expect(page).to have_content("No moves were suggested for “Topics in Start here”.")
          expect(page).to have_no_select(
            "Topics to organize",
            with_options: ["Topics in Start here"],
          )
          select "Topics in All topics", from: "Topics to organize"
          expect(page).to have_css("h3", text: "Start here")
          expect(page).to have_css("li", text: missing_topic.title)
          click_button("Apply to editor")
        end
        expect(prompts.size).to eq(2)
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
        click_button("Auto organize…")
        click_button("AI section suggestions")
        within(".d-modal") do
          expect(page).to have_content("Security")
          expect(page).to have_content(
            "These empty sections will be added to the end of your sidebar.",
          )
          click_button("Add sections to editor")
        end
      end
      expect(editor).to have_section_order(["Start here", "Reference", "Security"])
      expect(editor).to have_links_in_section("Security", count: 0)
      expect(editor).to have_link_in_section(indexed_topic.title, "Start here")
      expect(category.doc_categories_index.indexed_topic_ids).to contain_exactly(indexed_topic.id)
      DiscourseAi::Completions::Llm.with_prepared_responses(
        [{ placements: [{ topic: missing_topic.id, section: 2 }] }.to_json],
      ) do
        click_button("Auto organize…")
        click_button("AI topic placement")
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
      find(".section-add-menu-trigger", match: :first).click
      within(".section-add-menu-content") { click_button("Topic", exact: true) }
      chooser =
        PageObjects::Components::SelectKit.new(
          ".doc-category-index-editor__inline-topic-chooser .topic-chooser",
        )
      chooser.search(private_topic.id.to_s)
      expect(page).to have_css(".doc-category-index-editor__inline-topic-chooser .no-content")

      chooser.search(missing_topic.id.to_s)
      chooser.select_row_by_value(missing_topic.id)
      topic_field = ".doc-category-index-editor__link-edit-row .topic-chooser"
      replacement = PageObjects::Components::SelectKit.new(topic_field)
      expect(page).to have_css("#{topic_field} .selected-name", text: missing_topic.relative_url)
      expect(page).to have_field(with: missing_topic.title)

      editor.edit_link(indexed_topic.title)
      expect(page).to have_css("#{topic_field} .selected-name", text: indexed_topic.relative_url)
      replacement.expand
      replacement.search(private_topic.relative_url)
      expect(page).to have_css("#{topic_field} .no-content")
      expect(page).to have_no_css(
        ".doc-category-index-editor__link-label",
        text: private_topic.title,
      )
    end
  end

  it "opens the subcategory scope when only a child has missing topics" do
    category.doc_categories_index.sidebar_sections.first.sidebar_links.create!(
      topic: missing_topic,
      position: 1,
    )
    editor.visit_doc_index_tab(category)
    expect(page).to have_button("Review subcategory topics")
    expect(page).to have_no_button("Add all topics")
    find(".section-add-menu-trigger", match: :first).click
    find(".doc-category-index-editor__review-section-topics").click
    form = PageObjects::Components::FormKit.new(".doc-category-unindexed-topics .form-kit")
    expect(form.field("include_subcategories").value).to eq(true)
    expect(page).to have_css(
      ".doc-category-unindexed-topics [data-topic-id='#{subcategory_topic.id}']",
    )
    find(".doc-category-unindexed-topics .d-modal-cancel").click
    click_button("Review subcategory topics")
    expect(page).to have_css(
      ".doc-category-unindexed-topics [data-topic-id='#{subcategory_topic.id}']",
    )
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

  it "keeps the sections in place when adding and removing a reviewed topic" do
    resize_window(width: 768) do
      editor.visit_doc_index_tab(category)
      review = find(".doc-category-index-editor__review-topics")
      sections = find(".doc-category-index-editor__sections")
      start = sections.evaluate_script("this.offsetTop")
      review.click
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
      expect(page).to have_no_button("Review topics")
      expect(sections.evaluate_script("this.offsetTop")).to eq(start)

      expect(page).to have_css(
        ".fk-d-default-toast__message",
        text:
          I18n.t(
            "js.doc_categories.category_settings.sidebar_structure_editor.unindexed_topics.added",
            count: 1,
            section: "Reference",
          ),
      )
      expect(page).to have_no_css(".fk-d-default-toast__actions")

      click_button(I18n.t("js.reorder.remove", label: missing_topic.title), exact: true)

      expect(page).to have_no_css(
        ".doc-category-index-editor__link-label",
        text: missing_topic.title,
      )
      expect(page).to have_css(".doc-category-index-editor__missing-topics", text: "1 topic")
      expect(sections.evaluate_script("this.offsetTop")).to eq(start)
    end
  end

  it "reviews missing topics from a section without duplicating other sections" do
    editor.visit_doc_index_tab(category)
    within all(".doc-category-index-editor__section").last do
      find(".section-add-menu-trigger").click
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
