# frozen_string_literal: true

RSpec.describe "Documentation category type" do
  fab!(:admin)
  fab!(:category, :category_with_definition)

  let(:banner) { PageObjects::Components::AdminChangesBanner.new }
  let(:category_page) { PageObjects::Pages::Category.new }
  let(:editor) { PageObjects::Components::DocIndexEditor.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }
  let(:section_chooser) do
    PageObjects::Components::SelectKit.new(".composer-fields .doc-composer-placement__chooser")
  end

  before do
    SiteSetting.doc_categories_enabled = true
    SiteSetting.doc_categories_index_editor = true
    SiteSetting.enable_simplified_category_creation = true
    sign_in(admin)
  end

  it "opens the visual editor in the native tab after creating a Documentation category" do
    SiteSetting.doc_categories_enabled = false
    category_page.visit_new_category
    card = PageObjects::Components::CategoryTypeCard.new.find_type_card("documentation")
    expect(card).to have_css(".category-type-cards__card-icon .d-icon-book")
    card.click
    PageObjects::Components::FormKit.new(".form-kit").field("name").fill_in("Product docs")
    editor.switch_to_doc_index_tab
    expect(page).to have_no_content(I18n.t("js.category.type_settings_schema.site_settings"))
    banner.click_save

    expect(page).to have_no_current_path(%r{\A/new-category})
    created_category = Category.find_by!(name: "Product docs")
    visit(created_category.url)
    expect(sidebar).to have_section("categories")

    category_page.visit_general(created_category)
    editor.switch_to_doc_index_tab
    expect(page).to have_current_path("/c/#{created_category.slug}/edit/documentation")
    expect(page).to have_css(".discourse-docs-sidebar-panel", exact_text: "No sidebar links yet")
    expect(page).to have_css(".edit-category-documentation", count: 1)
    expect(editor).to have_editor
    expect(page).to have_button("Add section", disabled: false)
    expect(page).to have_no_css(".edit-category-doc-index")
    expect(SiteSetting.doc_categories_enabled).to eq(true)
    expect(created_category.reload.doc_categories_index).to be_mode_direct
    find(".edit-category-general a").click
    expect(sidebar).to have_section("categories")
  end

  it "creates initial sections before the category has topics" do
    category_page.visit_new_category
    PageObjects::Components::CategoryTypeCard.new.find_type_card("documentation").click
    form = PageObjects::Components::FormKit.new(".form-kit")
    form.field("name").fill_in("Product guides")
    editor.switch_to_doc_index_tab
    form.field("category_type_settings.doc_initial_sections").fill_in("Installation\nReference")
    banner.click_save

    expect(page).to have_no_current_path(%r{\A/new-category})
    category = Category.find_by!(name: "Product guides")
    expect(category.doc_categories_index.sidebar_structure.pluck(:text)).to eq(
      %w[Installation Reference],
    )

    visit(category.url)
    expect(sidebar).to have_section("categories")
    editor.visit_doc_index_tab(category)
    expect(editor).to have_section_title("Installation")
    expect(page).to have_css(".discourse-docs-sidebar-panel", exact_text: "No sidebar links yet")
    editor.switch_to_mode("mode_topic")
    expect(editor).to have_topic_mode
    expect(sidebar).to have_section("categories")
    editor.switch_to_mode("mode_direct")
    editor.add_manual_link(title: "About this site", url: "/about")
    expect(sidebar).to have_section_link("About this site", href: "/about")

    sign_in(Fabricate(:user))
    visit(category.url)
    expect(sidebar).to have_section("categories")
    visit(Fabricate(:topic_with_op, category:).relative_url)
    expect(sidebar).to have_section("categories")
  end

  it "offers to include existing topics during conversion" do
    topic = Fabricate(:topic_with_op, category:)
    category.update!(topic_count: 1)
    category_page.visit_general(category)
    selector = PageObjects::Components::DMenu.new(".category-type-selector")
    selector.expand
    selector.option(".category-type-selector__result.--category-type-documentation").click
    click_button("Add all topics")
    banner.click_save

    expect(page).to have_css(".edit-category-documentation")
    expect(category.reload.doc_categories_index.indexed_topic_ids).to contain_exactly(topic.id)
  end

  it "publishes an admin's topic to a chosen new section" do
    Fabricate(:doc_categories_index, category:, index_topic_id: -1)
    category_page.visit(category)
    category_page.new_topic_button.click
    composer = PageObjects::Components::Composer.new
    composer.fill_title("How to install the documentation tools")
    composer.fill_content("Follow these steps to install the documentation tools.")
    expect(section_chooser).to have_selected_name("Optional section")
    section_chooser.expand
    section_chooser.search("Installation")
    expect(section_chooser.component).to have_content(
      I18n.t("js.select_kit.create", content: "Installation"),
    )
    section_chooser.press_enter_in_filter
    expect(section_chooser).to have_selected_name("Installation")
    expect(category.doc_categories_index.sidebar_sections).to be_empty
    section_chooser.expand
    section_chooser.select_row_by_name("No section")
    expect(section_chooser).to have_selected_name("Optional section")
    section_chooser.expand
    section_chooser.search("Installation")
    section_chooser.press_enter_in_filter
    composer.create
    expect(page).to have_current_path(%r{/t/how-to-install-the-documentation-tools/})
    expect(
      category
        .reload
        .doc_categories_index
        .sidebar_sections
        .find_by!(title: "Installation")
        .sidebar_links
        .sole
        .topic
        .title,
    ).to eq("How to install the documentation tools")
  end

  it "discards a draft section along with its topic" do
    index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
    category_page.visit(category)
    category_page.new_topic_button.click
    composer = PageObjects::Components::Composer.new
    composer.fill_title("Documentation still in progress")
    composer.fill_content("This topic and its section are only a draft.")
    section_chooser.expand
    section_chooser.search("Draft guides")
    section_chooser.press_enter_in_filter
    expect(section_chooser).to have_selected_name("Draft guides")

    composer.discard
    PageObjects::Modals::DiscardDraft.new.click_discard

    expect(composer).to be_closed
    expect(index.sidebar_sections).to be_empty
    category_page.new_topic_button.click
    expect(section_chooser).to have_selected_name("Optional section")
  end

  it "lets an admin choose an existing sidebar section inline" do
    SiteSetting.enable_composer_redesign = false
    index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
    section = Fabricate(:doc_categories_sidebar_section, index:, title: "Reference")
    category_page.visit(category)
    category_page.new_topic_button.click
    composer = PageObjects::Components::Composer.new
    composer.fill_title("A reference for workspace settings")
    composer.fill_content("Use this reference to configure your workspace settings.")
    section_chooser.expand
    section_chooser.search("reference")
    expect(section_chooser).to have_option_name(section.title)
    expect(section_chooser).to have_no_option_name("reference")
    section_chooser.select_row_by_name(section.title)
    section_chooser.expand
    section_chooser.search("Unused name")
    section_chooser.collapse_with_escape
    expect(section_chooser).to have_selected_name(section.title)
    expect(index.sidebar_sections.pluck(:title)).to eq([section.title])
    expect(section_chooser).to have_selected_name(section.title)
    composer.create
    expect(page).to have_current_path(%r{/t/a-reference-for-workspace-settings/})
    expect(section.sidebar_links.sole.topic.title).to eq("A reference for workspace settings")
  end

  it "shows and changes the current section when editing a topic" do
    index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
    source = Fabricate(:doc_categories_sidebar_section, index:, title: "Reference")
    destination = Fabricate(:doc_categories_sidebar_section, index:, title: "Guides")
    topic = Fabricate(:topic_with_op, category:)
    link =
      Fabricate(
        :doc_categories_sidebar_link,
        sidebar_section: source,
        topic:,
        title: "Custom label",
      )
    topic_page = PageObjects::Pages::Topic.new
    topic_page.visit_topic(topic)
    topic_page.expand_post_actions(topic.first_post)
    topic_page.click_post_action_button(topic.first_post, :edit)
    expect(section_chooser).to have_selected_name(source.title)
    section_chooser.expand
    section_chooser.select_row_by_name(destination.title)
    PageObjects::Components::Composer.new.create
    expect(page).to have_no_css(".composer-fields")
    expect(link.reload).to have_attributes(
      sidebar_section_id: destination.id,
      title: "Custom label",
    )
  end

  it "keeps the automatic section link-only across a category save" do
    category = Fabricate(:documentation_category)
    index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
    Fabricate(:doc_categories_sidebar_section, index:, title: "All guides", auto_index: true)
    editor.visit_doc_index_tab(category)
    find(".section-add-menu-trigger").click
    within(".section-add-menu-content") do
      expect(page).to have_button("Topic")
      expect(page).to have_button("Link")
      expect(page).to have_no_button("Subsection")
    end
    find(".section-add-menu-trigger").click
    expect(page).to have_no_css(".section-add-menu-content")
    title = find(".doc-category-index-editor__section-title")
    title.click
    title.fill_in(with: "Guides")
    expect(title.value).to eq("Guides")
    editor.save_category
    expect(editor).to have_no_pending_changes
    expect(index.reload.auto_index_section.title).to eq("Guides")
    find(".section-add-menu-trigger").click
    expect(page).to have_css(".section-add-menu-content")
    expect(page).to have_no_button("Subsection")
  end

  it "allows existing placements but hides section creation when the index is full" do
    index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
    parent = Fabricate(:doc_categories_sidebar_section, index:, title: "Reference")
    Fabricate(:doc_categories_sidebar_section, index:, title: "Settings", parent_section: parent)
    hidden = Fabricate(:doc_categories_sidebar_section, index:, title: "Hidden")
    hidden_topic = Fabricate(:topic, visible: false, category:)
    Fabricate(
      :doc_categories_sidebar_link,
      sidebar_section: hidden,
      topic: hidden_topic,
      href: hidden_topic.relative_url,
    )

    stub_const(DocCategories::Index, :MAX_SECTIONS, 3) do
      category_page.visit(category)
      category_page.new_topic_button.click
      section_chooser.expand
      expect(section_chooser).to have_no_option_name("Hidden")
      section_chooser.search("More guides")
      expect(section_chooser.component).to have_css(".no-content")
      expect(section_chooser).to have_no_option_name("More guides")
      section_chooser.search("Settings")
      section_chooser.select_row_by_name("Reference / Settings")
      section_chooser.expand
      section_chooser.select_row_by_name("No section")
      expect(section_chooser).to have_selected_name("Optional section")
    end
  end

  it "omits full sections while keeping available subsections in the composer" do
    index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
    parent = Fabricate(:doc_categories_sidebar_section, index:, title: "Reference")
    Fabricate(:doc_categories_sidebar_link, sidebar_section: parent, title: "Start", href: "/about")
    Fabricate(:doc_categories_sidebar_section, index:, title: "Settings", parent_section: parent)
    stub_const(DocCategories::Index, :MAX_LINKS_PER_SECTION, 1) do
      category_page.visit(category)
      category_page.new_topic_button.click
      section_chooser.expand
      expect(section_chooser).to have_option_name("Reference / Settings")
      expect(section_chooser.component).to have_css(
        ".doc-composer-placement__parent",
        exact_text: "Reference",
      )
      expect(section_chooser.component).to have_css(".select-kit-row", exact_text: "Settings")
      expect(section_chooser).to have_no_option_name("Reference")
      section_chooser.search("Reference")
      expect(section_chooser).to have_no_option_name("Reference")
      section_chooser.select_row_by_name("Reference / Settings")
      expect(section_chooser.component).to have_css("summary .name", exact_text: "Settings")
    end
  end

  if defined?(DiscourseAi::Completions::Llm)
    it "keeps manual organization available when AI is enabled without a default model" do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.ai_default_llm_model = ""
      category = Fabricate(:documentation_category)
      index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
      Fabricate(:doc_categories_sidebar_section, index:, title: "Guides")
      editor.visit_doc_index_tab(category)
      find(".doc-category-index-editor__options-trigger").click
      expect(page).to have_button(I18n.t("js.doc_categories.organize.views"))
      expect(page).to have_no_button(
        I18n.t("js.doc_categories.organize.placements"),
        disabled: :all,
      )
      expect(page).to have_no_button(I18n.t("js.doc_categories.organize.sections"), disabled: :all)

      category_page.visit(category)
      category_page.new_topic_button.click
      section_chooser.expand
      expect(section_chooser).to have_option_name("Guides")
      expect(section_chooser).to have_no_option_name("Ask AI when I publish")
    end

    it "asks the author to confirm the suggested section at publish time" do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.ai_default_llm_model = Fabricate(:fake_model).id
      index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
      section = Fabricate(:doc_categories_sidebar_section, index:, title: "Installation")
      category_page.visit(category)
      category_page.new_topic_button.click
      composer = PageObjects::Components::Composer.new
      composer.fill_title("Install the documentation tools")
      composer.fill_content("Follow these steps to install the documentation tools.")
      section_chooser.expand
      section_chooser.select_row_by_name("Ask AI when I publish")
      DiscourseAi::Completions::Llm.with_prepared_responses(
        [{ placements: [{ topic: 0, section: 0 }] }.to_json],
      ) do
        composer.create
        expect(page).to have_content("AI suggests “Installation”")
        expect(section.sidebar_links).to be_empty
        click_button("Publish and add to section")
        expect(page).to have_current_path(%r{/t/install-the-documentation-tools/})
      end
      expect(section.sidebar_links.reload.sole.topic.title).to eq("Install the documentation tools")
    end
  end

  it "asks moderators to have an admin enable the plugin" do
    SiteSetting.doc_categories_enabled = false
    SiteSetting.moderators_manage_categories = true
    sign_in(Fabricate(:moderator))

    category_page.visit_new_category
    card = PageObjects::Components::CategoryTypeCard.new.find_type_card("documentation")

    expect(card).to have_button("Documentation", disabled: true)
    expect(card).to have_content("Requires Documentation Categories plugin")
    expect(card).to have_button("Ask an admin to enable the Documentation Categories plugin")
  end

  it "preserves the topic index when the Documentation type is added and removed" do
    topic = Fabricate(:topic_with_op, category:)
    index = Fabricate(:doc_categories_index, category:, index_topic: topic)
    section = Fabricate(:doc_categories_sidebar_section, index:)
    Fabricate(
      :doc_categories_sidebar_link,
      sidebar_section: section,
      title: "Reference",
      href: "/about",
    )
    category_page.visit_general(category)
    selector = PageObjects::Components::DMenu.new(".category-type-selector")
    selector.expand
    selector.option(".category-type-selector__result.--category-type-documentation").click
    banner.click_save

    expect(page).to have_css(".edit-category-documentation")
    editor.switch_to_doc_index_tab
    expect(editor).to have_topic_mode

    category_page.visit_general(category)
    selector.remove_selected_option(I18n.t("category_types.documentation.name"))
    banner.click_save

    expect(banner).to be_hidden
    expect(page).to have_no_css(".edit-category-documentation")
    expect(index.reload.index_topic_id).to eq(topic.id)

    visit(topic.relative_url)
    expect(sidebar).to have_section("categories")

    category_page.visit_general(category)
    selector.expand
    selector.option(".category-type-selector__result.--category-type-documentation").click
    banner.click_save
    expect(banner).to be_hidden
    visit(category.url)
    expect(sidebar).to have_section_link("Reference", href: "/about")
  end

  it "restores the default sidebar on removing Documentation from a subcategory with a visual index" do
    parent = Fabricate(:documentation_category)
    child = Fabricate(:documentation_category, parent_category: parent)
    topic = Fabricate(:topic_with_op, category: child)
    [parent, child].each do |category|
      index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
      section = Fabricate(:doc_categories_sidebar_section, index:)
      Fabricate(
        :doc_categories_sidebar_link,
        sidebar_section: section,
        title: category.name,
        href: "/about",
      )
    end

    visit(topic.relative_url)
    expect(sidebar).to have_section_link(child.name, href: "/about")
    try_until_success do
      expect(
        page.evaluate_script(
          "MessageBus.callbacks.find((c) => c.channel === '/categories')?.last_id ?? -1",
        ),
      ).to be >= 0
    end

    Categories::Unconfigure.call!(
      guardian: admin.guardian,
      params: {
        category_id: child.id,
        category_type: "documentation",
      },
    )
    expect(sidebar).to have_section("categories")
    visit(child.url)
    expect(sidebar).to have_section("categories")
    visit(parent.url)
    expect(sidebar).to have_section_link(parent.name, href: "/about")
  end
end
