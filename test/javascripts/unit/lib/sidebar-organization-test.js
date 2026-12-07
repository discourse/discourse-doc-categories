import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { bulkAddProposal } from "discourse/plugins/discourse-doc-categories/discourse/lib/sidebar-organization";

module("Unit | Lib | sidebar-organization", function (hooks) {
  setupTest(hooks);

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
