import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  bulkAddProposal,
  popularityProposal,
} from "discourse/plugins/discourse-doc-categories/discourse/lib/sidebar-organization";

module("Unit | Lib | sidebar-organization", function (hooks) {
  setupTest(hooks);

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
    const { groups } = await bulkAddProposal(
      { args: { categoryId: 1 }, sections: [], allSections: [] },
      () => false
    );
    assert.deepEqual(pages, [0, 1, 2, 3, 4]);
    assert.deepEqual(
      groups.map((s) => s.topics.length),
      [200, 1]
    );
    assert.notStrictEqual(groups[0].label, groups[1].label);
  });
});
