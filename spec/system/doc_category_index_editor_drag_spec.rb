# frozen_string_literal: true

# Characterization of the index editor's drag behaviour, written against the
# hand-rolled implementation so it can hold that behaviour still while the
# implementation is replaced by core's drag primitives. Nothing here names how a
# drag is wired: it drives real pointer input and asserts on the resulting order,
# so it is worth the same either side of that change.
#
# Real drags rather than synthetic events, deliberately. A synthetic sequence
# asserts that the handlers a test dispatches to are the handlers the browser
# would have reached, which is the one thing a rewrite of the event plumbing
# changes.
#
# Selectors are built with Playwright's `:has-text()` rather than a position: an
# index is exactly what a reorder changes, so a selector built from one would
# follow the row it was meant to pin.
describe "Doc Category Index Editor | dragging" do
  fab!(:admin)
  fab!(:category, :documentation_category)

  let(:editor) { PageObjects::Components::DocIndexEditor.new }

  # Above and below the target's midpoint. Its centre is the ambiguous point and
  # resolves the same way every time, so a before/after drop has to aim off it.
  let(:above) { { x: 40, y: 4 } }
  let(:below) do
    { x: 40, y: find(editor.link_selector("Second")).evaluate_script("this.clientHeight - 4") }
  end

  let(:first_link) { ".doc-category-index-editor__link:has-text('First')" }
  let(:second_link) { ".doc-category-index-editor__link:has-text('Second')" }

  # A row is the drop target, but only its handle is draggable, so a drag has to
  # be pressed there. Pressing the row instead starts nothing, and the drag then
  # fails silently: the order simply does not change, which any assertion that
  # the order stayed put would happily accept.
  let(:second_link_grip) { "#{second_link} .doc-category-index-editor__drag-handle" }
  let(:first_link_grip) { "#{first_link} .doc-category-index-editor__drag-handle" }

  # The links list itself, not the whole body: a section with no rows is the one
  # case where the list's own root is the drop target, and it marks that state.
  let(:spare_section_body) do
    "#{editor.section_selector("Spare")} .doc-category-index-editor__link-list"
  end

  before do
    SiteSetting.doc_categories_enabled = true
    SiteSetting.doc_categories_index_editor = true
    SiteSetting.enable_simplified_category_creation = true
    sign_in(admin)
  end

  context "with two links in one section" do
    before do
      editor.visit_doc_index_tab(category)
      editor.switch_to_mode("mode_direct")
      editor.add_section(title: "Guides")
      editor.add_manual_link(title: "First", url: "/first")
      editor.add_manual_link(title: "Second", url: "/second")
    end

    it "reorders a link dropped above another" do
      expect(editor.link_labels).to eq(%w[First Second])

      drag_and_drop(source: second_link_grip, target: first_link, target_position: above)

      expect(editor).to have_link_order(%w[Second First])
    end

    # The mirror of the test above, through the other branch of the midpoint
    # check. Asserting instead that a drop below leaves the order alone would
    # pass just as well against a drag that never started, which is precisely how
    # a broken drag hides.
    it "reorders a link dropped below another" do
      drag_and_drop(source: first_link_grip, target: second_link, target_position: below)

      expect(editor).to have_link_order(%w[Second First])
    end

    it "keeps the reorder after saving and reloading" do
      drag_and_drop(source: second_link_grip, target: first_link, target_position: above)
      expect(editor).to have_link_order(%w[Second First])

      editor.save_category
      expect(editor).to have_no_pending_changes
      page.refresh

      expect(editor).to have_link_order(%w[Second First])
    end
  end

  context "with links in two sections" do
    before do
      editor.visit_doc_index_tab(category)
      editor.switch_to_mode("mode_direct")
      editor.add_section(title: "Guides")
      editor.add_manual_link(title: "First", url: "/first")
      editor.add_section(title: "Reference")
      editor.add_manual_link(title: "Second", url: "/second")
    end

    it "moves a link into another section" do
      drag_and_drop(source: second_link_grip, target: first_link, target_position: above)

      expect(editor).to have_link_order(%w[Second First])
      expect(editor.links_in_section("Reference")).to be_empty
      expect(editor.links_in_section("Guides")).to eq(%w[Second First])
    end

    it "reorders top-level sections by their header grip and saves their contents in place" do
      reference = editor.section_selector("Reference")
      drag_and_drop(
        source: "#{reference} .doc-category-index-editor__move-section",
        target: editor.section_selector("Guides"),
        target_position: above,
      )
      expect(editor).to have_section_order(%w[Reference Guides])

      editor.save_category
      expect(editor).to have_no_pending_changes
      page.refresh

      expect(editor).to have_section_order(%w[Reference Guides])
      expect(editor.links_in_section("Reference")).to eq(["Second"])
      expect(editor.links_in_section("Guides")).to eq(["First"])
    end
  end

  it "drags a subsection and its links into another top-level section" do
    index = Fabricate(:doc_categories_index, category: category, index_topic_id: -1)
    guides = index.sidebar_sections.create!(title: "Guides", position: 0)
    setup = index.sidebar_sections.create!(title: "Setup", parent_section: guides, position: 0)
    setup.sidebar_links.create!(href: "/install", title: "Install", position: 0)
    index.sidebar_sections.create!(title: "Spare", position: 1)
    editor.visit_doc_index_tab(category)

    drag_and_drop(
      source: "#{editor.section_selector("Setup")} .doc-category-index-editor__move-section",
      target: spare_section_body,
    )

    expect(editor).to have_link_in_section("Install", "Spare")
    editor.save_category
    expect(editor).to have_no_pending_changes
    page.refresh
    within(editor.section_selector("Spare")) do
      expect(editor).to have_link_in_section("Install", "Setup")
    end
  end

  context "with a section taller than 600px that fits in the viewport" do
    let(:guide_count) { 14 }
    let(:tall_grip) do
      "#{editor.section_selector("Guides")} .doc-category-index-editor__move-section"
    end
    let(:target_header) do
      "#{editor.section_selector("Reference")} .doc-category-index-editor__section-header"
    end

    before do
      index = Fabricate(:doc_categories_index, category: category, index_topic_id: -1)
      reference = index.sidebar_sections.create!(title: "Reference", position: 0)
      reference.sidebar_links.create!(title: "Overview", href: "/overview", position: 0)
      guides = index.sidebar_sections.create!(title: "Guides", position: 1)
      guide_count.times do |n|
        guides.sidebar_links.create!(title: "Guide #{n}", href: "/guides/#{n}", position: n)
      end
      editor.visit_doc_index_tab(category)
    end

    it "folds the source while dragging and restores it on drop" do
      resize_window(width: 1200, height: 900) do
        expect(editor).to have_link_in_section("Guide 0", "Guides")
        drag_and_hold(from: tall_grip, over: target_header, to: target_header) do
          expect(editor).to have_links_in_section("Guides", count: 0)
          expect(editor).to have_link_in_section("Overview", "Reference")
        end
        expect(editor).to have_section_order(%w[Guides Reference])
        expect(editor).to have_links_in_section("Guides", count: guide_count)
      end
    end

    it "restores the selected sections when a bulk drag is cancelled" do
      resize_window(width: 1200, height: 900) do
        editor.toggle_batch_mode
        editor.select_section("Guides")
        editor.select_section("Reference")
        drag_and_hold(from: editor.batch_drag_handle, over: target_header, to: target_header) do
          expect(editor).to have_links_in_section("Guides", count: 0)
          expect(editor).to have_link_in_section("Overview", "Reference")
          page.driver.with_playwright_page { |browser| browser.keyboard.press("Escape") }
        end
        expect(editor).to have_links_in_section("Guides", count: guide_count)
        expect(editor).to have_section_order(%w[Reference Guides])
        expect(editor).to have_no_pending_changes
      end
    end

    it "folds a tall section during a touch drag and reopens it when the gesture is cancelled",
       mobile: true do
      resize_window(width: 390, height: 900) do
        editor.hold_section_grip_with_touch("Guides") do
          expect(editor).to have_links_in_section("Guides", count: 0)
          expect(editor).to have_link_in_section("Overview", "Reference")
        end
        expect(editor).to have_links_in_section("Guides", count: guide_count)
        expect(editor).to have_no_pending_changes
      end
    end
  end

  context "with an empty section" do
    before do
      editor.visit_doc_index_tab(category)
      editor.switch_to_mode("mode_direct")
      editor.add_section(title: "Guides")
      editor.add_manual_link(title: "First", url: "/first")
      editor.add_section(title: "Spare")
    end

    # The one case a link has no row to aim at. It lands IN the section rather
    # than beside one of its rows, which is why the body is a target of its own
    # resolving `inside`, nested in a row target that only takes sections.
    it "takes a link dropped into a section with no rows" do
      expect(editor.links_in_section("Spare")).to be_empty

      drag_and_drop(source: first_link_grip, target: spare_section_body)

      expect(editor).to have_link_order(%w[First])
      expect(editor.links_in_section("Spare")).to eq(%w[First])
      expect(editor.links_in_section("Guides")).to be_empty
    end
  end
end
