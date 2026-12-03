import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { MAX_LINKS_PER_SECTION } from "discourse/plugins/discourse-doc-categories/discourse/lib/constants";
import {
  placementSources,
  popularityProposal,
  topicProposal,
} from "discourse/plugins/discourse-doc-categories/discourse/lib/sidebar-organization";

module("Unit | Lib | sidebar-organization", function (hooks) {
  setupTest(hooks);

  test("offers placement sources only when topics have another destination with room", function (assert) {
    const full = {
      title: "Full",
      items: Array.from({ length: MAX_LINKS_PER_SECTION }, (_, i) => ({
        topic_id: i + 1,
      })),
    };
    const guides = { title: "Guides", items: [{ href: "/t/guide/42" }] };
    const editor = {
      allSections: [full, guides],
      sectionPath: (s) => s.title,
      unindexedTopicCount: 0,
    };
    assert.deepEqual(
      placementSources(editor).map((s) => s.section),
      [full],
      "only the full section has somewhere to move its topics"
    );
    editor.allSections.push({
      title: "Resources",
      items: [{ href: "https://example.com/t/guide/12" }],
    });
    assert.deepEqual(
      placementSources(editor).map((s) => s.section),
      [full, guides],
      "a section with external links can receive topics but offers none to move"
    );
    editor.allSections = [full];
    editor.unindexedTopicCount = 2;
    assert.deepEqual(
      placementSources(editor),
      [],
      "even missing topics need an available destination"
    );
  });

  test("can place already-indexed topics into just the newly added sections", async function (assert) {
    const source = {
      title: "Imported",
      items: [{ title: "A linked topic", topic_id: 42 }],
    };
    const destination = { title: "Guides", items: [] };
    const sections = [source, { title: "Reference", items: [] }, destination];
    const editor = {
      args: { categoryId: 1 },
      sections,
      allSections: sections,
      sectionPath: (section) => section.title,
      unindexedTopicCount: 0,
    };
    assert.deepEqual(
      placementSources(editor, [destination]).map((option) => option.section),
      [source],
      "an indexed section is still a source when there are no missing topics"
    );
    pretender.post("/doc-categories/indexes/1/suggestions", (req) => {
      assert.deepEqual(JSON.parse(req.requestBody), {
        mode: "placements",
        source: "sidebar",
        sections: ["Guides"],
        topic_ids: [42],
      });
      return response({ suggestions: [{ topic: 42, section: 0 }] });
    });
    const [placement] = await topicProposal(
      editor,
      "placements",
      () => false,
      source,
      { placementSections: [destination] }
    );
    assert.strictEqual(placement.section, destination);
    assert.deepEqual(placement.links, source.items);
  });

  test("ranks sections by total views while preserving external links, ties and the untitled root", async function (assert) {
    const item = (id) => ({
      title: `T${id}`,
      href: `/t/-/${id}`,
      topic_id: id,
    });
    const pinned = { title: "", items: [item(1)] };
    const ref = { title: "Reference", items: [item(2)] };
    const start = {
      title: "Start",
      items: [
        item(3),
        { title: "External", href: "https://example.com" },
        item(4),
        item(5),
      ],
    };
    const sections = [pinned, ref, start];
    pretender.post("/doc-categories/indexes/1/topic_views", () =>
      response({ views: { 1: 1, 2: 5, 3: 1, 4: 12, 5: 12 } })
    );
    const { groups, totalViews } = await popularityProposal({
      args: { categoryId: 1 },
      sections,
      sectionPath: (s) => s.title || "Untitled",
    });
    assert.deepEqual(groups[0].preview, ["T4", "External", "T5", "T3"]);
    assert.deepEqual(groups[1].order, [pinned, start, ref]);
    assert.strictEqual(totalViews, 31, "includes views from all linked topics");
    assert.deepEqual(sections, [pinned, ref, start]);
  });

  test("previews every page of missing topics and splits full sections", async function (assert) {
    const pages = [];
    pretender.post("/doc-categories/indexes/1/unindexed_topics", (req) => {
      const { page } = JSON.parse(req.requestBody);
      pages.push(page);
      const topics = Array.from({ length: page === 4 ? 1 : 50 }, (_, i) => ({
        id: page * 50 + i + 1,
        title: `T${i}`,
      }));
      return response({ topics, total_count: 201, per_page: 50 });
    });
    const changes = await topicProposal(
      { args: { categoryId: 1 }, sections: [], allSections: [] },
      "add_all",
      () => false
    );
    assert.deepEqual(pages, [0, 1, 2, 3, 4]);
    assert.deepEqual(
      changes.map((s) => s.topics.length),
      [200, 1]
    );
    assert.notStrictEqual(changes[0].label, changes[1].label);
  });
});
