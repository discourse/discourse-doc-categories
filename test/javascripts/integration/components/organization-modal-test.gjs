import {
  click,
  find,
  render,
  select,
  settled,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import OrganizationModal from "discourse/plugins/discourse-doc-categories/discourse/components/doc-category-index-editor/organization-modal";

const status = ".doc-category-organization__progress[role='status']";
const sourcePicker = "select[name=source]";
const primaryAction = ".d-modal__footer .btn-primary";

async function openSectionReview(owner) {
  await render(<template><ModalContainer /></template>);
  owner.lookup("service:modal").show(OrganizationModal, {
    model: {
      editor: { args: { categoryId: 1 }, allSections: [] },
      mode: "sections",
    },
  });
}

module("Integration | Component | OrganizationModal", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the current topic range until the section preview is ready", async function (assert) {
    const listing = Promise.withResolvers();
    const reviews = [Promise.withResolvers(), Promise.withResolvers()];
    let batch = 0;
    pretender.post(
      "/doc-categories/indexes/1/unindexed_topics",
      async (request) => {
        await listing.promise;
        const { page } = JSON.parse(request.requestBody);
        const topics = Array.from({ length: page === 0 ? 50 : 1 }, (_, i) => ({
          id: page * 50 + i + 1,
        }));
        return response({ topics, total_count: 51, per_page: 50 });
      }
    );
    pretender.post("/doc-categories/indexes/1/suggestions", async () => {
      await reviews[batch++].promise;
      return response({ suggestions: ["Getting started"] });
    });

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(OrganizationModal, {
      model: {
        editor: { args: { categoryId: 1 }, allSections: [] },
        mode: "sections",
      },
    });
    try {
      await waitUntil(() => find(status));
      assert.dom(status).hasText("Finding topics…");
      listing.resolve();
      await waitUntil(() => batch === 1);
      assert.dom(status).hasText("Reviewing topics 1–50 of 51…");
      reviews[0].resolve();
      await waitUntil(() => batch === 2);
      assert.dom(status).hasText("Reviewing topic 51 of 51…");
    } finally {
      listing.resolve();
      reviews.forEach((review) => review.resolve());
      await settled();
    }
    assert.dom(status).doesNotExist();
    assert.dom(".d-modal__body h3").hasText("Getting started");
  });

  test("tracks placement progress for the selected source when switching during a review", async function (assert) {
    const items = Array.from({ length: 51 }, (_, i) => ({
      topic_id: i + 1,
      title: `Topic ${i + 1}`,
    }));
    items.push({ href: "/t/duplicate/1" }, { href: "https://example.com/" });
    const sections = [
      { title: "Imported", items },
      { title: "Reference", items: [] },
    ];
    const missing = Promise.withResolvers();
    const reviews = [Promise.withResolvers(), Promise.withResolvers()];
    let batch = 0;
    pretender.post("/doc-categories/indexes/1/unindexed_topics", () =>
      response({ topics: [{ id: 100 }], total_count: 1, per_page: 50 })
    );
    pretender.post("/doc-categories/indexes/1/suggestions", async (request) => {
      const { source, topic_ids } = JSON.parse(request.requestBody);
      if (source === "sidebar") {
        await reviews[batch++].promise;
        return response({ suggestions: [{ topic: topic_ids[0], section: 0 }] });
      }
      await missing.promise;
      return response({ suggestions: [] });
    });

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(OrganizationModal, {
      model: {
        mode: "placements",
        editor: {
          args: { categoryId: 1 },
          sections,
          allSections: sections,
          sectionPath: (section) => section.title,
          unindexedTopicCount: 1,
        },
      },
    });
    let changeSource;
    try {
      await waitUntil(() => find(status)?.textContent.includes("1 of 1"));
      assert.dom(status).hasText("Reviewing topic 1 of 1…");
      assert
        .dom(sourcePicker)
        .exists("the admin can choose a different topic source");
      const gap =
        find(status).getBoundingClientRect().top -
        find(sourcePicker).getBoundingClientRect().bottom;
      assert.true(
        gap > 0,
        "there is space between the dropdown and the progress message"
      );
      changeSource = select("select[name=source]", "0");
      await waitUntil(() => batch === 1);
      assert.dom(status).hasText("Reviewing topics 1–50 of 51…");
      reviews[0].resolve();
      await waitUntil(() => batch === 2);
      assert.dom(status).hasText("Reviewing topic 51 of 51…");
      reviews[1].resolve();
      await waitUntil(() => find(".d-modal__body h3"));
    } finally {
      missing.resolve();
      reviews.forEach((review) => review.resolve());
      await changeSource;
      await settled();
    }
    assert.dom(status).doesNotExist();
    assert.dom(".d-modal__body h3").hasText("Reference");
    assert.dom("select[name=source]").hasValue("0");
  });

  test("automatically retries a disconnected placement request and keeps the completed batches", async function (assert) {
    const sections = [{ title: "Guides", items: [] }];
    const requests = [];
    pretender.post("/doc-categories/indexes/1/unindexed_topics", (request) => {
      const { page } = JSON.parse(request.requestBody);
      const topics = Array.from({ length: page === 10 ? 5 : 50 }, (_, i) => {
        const id = page * 50 + i + 1;
        return { id, title: `Guide ${id}` };
      });
      return response({ topics, total_count: 505, per_page: 50 });
    });
    pretender.post("/doc-categories/indexes/1/suggestions", (request) => {
      const {
        topic_ids: [topic],
      } = JSON.parse(request.requestBody);
      requests.push(topic);
      if (requests.length === 6) {
        request.onerror(new ProgressEvent("error"));
      }
      return response({ suggestions: [{ topic, section: 0 }] });
    });

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(OrganizationModal, {
      model: {
        mode: "placements",
        editor: {
          args: { categoryId: 1 },
          sections,
          allSections: sections,
          sectionPath: (section) => section.title,
          unindexedTopicCount: 505,
        },
      },
    });
    await settled();
    assert.dom(sourcePicker).doesNotExist("missing topics are the only source");
    assert.deepEqual(
      requests,
      [1, 51, 101, 151, 201, 251, 251, 301, 351, 401, 451, 501],
      "only the interrupted batch is retried"
    );
    assert.dom(".d-modal__body li:first-child").hasText("Guide 1");
    assert.dom(".d-modal__body li:last-child").hasText("Guide 501");
  });

  test("pauses while offline and resumes when the browser reconnects", async function (assert) {
    let online = false;
    sinon.stub(navigator, "onLine").get(() => online);
    let requests = 0;
    pretender.post("/doc-categories/indexes/1/unindexed_topics", (request) => {
      requests++;
      if (!online) {
        request.onerror(new ProgressEvent("error"));
      }
      return response({ topics: [], total_count: 0, per_page: 50 });
    });
    await openSectionReview(this.owner);
    await settled();
    assert
      .dom(status)
      .includesText("The review will resume when you’re back online.");
    assert.dom(primaryAction).doesNotExist("no retry click is needed");
    assert.strictEqual(requests, 1, "no polling while offline");
    online = true;
    window.dispatchEvent(new Event("online"));
    await settled();
    assert.strictEqual(requests, 2, "reconnection resumes the pending request");
    assert.dom(status).doesNotExist("the preview finished");
  });

  test("shows the missing-topic preview when the last other source has no suggestions", async function (assert) {
    const sections = [
      { title: "Imported", items: [{ topic_id: 1, title: "Indexed" }] },
      { title: "Guides", items: [] },
    ];
    const requests = [];
    pretender.post("/doc-categories/indexes/1/unindexed_topics", () =>
      response({
        topics: [{ id: 2, title: "Missing" }],
        total_count: 1,
        per_page: 50,
      })
    );
    pretender.post("/doc-categories/indexes/1/suggestions", (request) => {
      const { source } = JSON.parse(request.requestBody);
      requests.push(source ?? "missing");
      return response({
        suggestions: source === "sidebar" ? [] : [{ topic: 2, section: 1 }],
      });
    });
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(OrganizationModal, {
      model: {
        mode: "placements",
        editor: {
          args: { categoryId: 1 },
          sections,
          allSections: sections,
          sectionPath: (section) => section.title,
          unindexedTopicCount: 1,
        },
      },
    });
    await settled();
    await select(sourcePicker, "0");
    assert
      .dom(sourcePicker)
      .doesNotExist("missing topics became the only source");
    assert
      .dom(".d-modal__body li")
      .hasText("Missing", "its preview remains actionable");
    assert.dom(primaryAction).isEnabled();
    assert.deepEqual(
      requests,
      ["missing", "sidebar"],
      "the completed preview is reused"
    );
  });

  test("closing an offline preview cancels its retry", async function (assert) {
    sinon.stub(navigator, "onLine").get(() => false);
    let requests = 0;
    pretender.post("/doc-categories/indexes/1/unindexed_topics", (request) => {
      requests++;
      request.onerror(new ProgressEvent("error"));
      return response({});
    });
    await openSectionReview(this.owner);
    await settled();
    await click(".d-modal-cancel");
    window.dispatchEvent(new Event("online"));
    await settled();
    assert.strictEqual(
      requests,
      1,
      "a closed review sends no requests on reconnection"
    );
  });

  test("keeps the completed section suggestions through automatic and manual model retries", async function (assert) {
    const requests = [];
    pretender.post("/doc-categories/indexes/1/unindexed_topics", (request) => {
      const { page } = JSON.parse(request.requestBody);
      const topics =
        page === 0
          ? Array.from({ length: 50 }, (_, i) => ({ id: i + 1 }))
          : [{ id: 51 }];
      return response({ topics, total_count: 51, per_page: 50 });
    });
    pretender.post("/doc-categories/indexes/1/suggestions", (request) => {
      const {
        topic_ids: [first],
      } = JSON.parse(request.requestBody);
      requests.push(first);
      if (first === 1) {
        return response({ suggestions: ["Guides"] });
      }
      return requests.length <= 5
        ? response(422, {
            errors: ["The model could not provide suggestions."],
            retryable: true,
          })
        : response({ suggestions: ["Reference"] });
    });

    await openSectionReview(this.owner);
    await settled();
    assert.deepEqual(requests, [1, 51, 51, 51, 51]);
    assert.dom(status).hasText("Reviewing topic 51 of 51…");
    assert.dom(primaryAction).hasText("Retry this batch");
    await click(primaryAction);
    assert.deepEqual(requests, [1, 51, 51, 51, 51, 51]);
    assert.dom(".d-modal__body h3:first-of-type").hasText("Guides");
    assert.dom(".d-modal__body h3:last-of-type").hasText("Reference");
  });

  test("splits oversized batches and keeps suggestions from before and after a skipped topic", async function (assert) {
    pretender.post("/doc-categories/indexes/1/unindexed_topics", (request) => {
      const { page } = JSON.parse(request.requestBody);
      return response({
        topics: Array.from({ length: page === 0 ? 50 : 4 }, (_, i) => ({
          id: page * 50 + i + 1,
        })),
        total_count: 54,
        per_page: 50,
      });
    });
    const batches = [];
    pretender.post("/doc-categories/indexes/1/suggestions", (request) => {
      const { topic_ids: ids } = JSON.parse(request.requestBody);
      batches.push([ids[0], ids.length]);
      if (ids[0] === 1) {
        return response({ suggestions: ["Guides"] });
      }
      if (ids.length > 2 || ids.includes(53)) {
        return response(422, { error_type: "context_too_large" });
      }
      return response({
        suggestions: [ids[0] === 51 ? "Reference" : "Examples"],
      });
    });

    await openSectionReview(this.owner);
    await settled();

    assert.deepEqual(batches, [
      [1, 50],
      [51, 4],
      [51, 2],
      [53, 2],
      [53, 1],
      [54, 1],
    ]);
    assert.dom(".d-modal__body h3").exists({ count: 3 });
    assert.dom(".d-modal__body .alert-warning").includesText("one topic");
    assert.dom(primaryAction).isEnabled();
  });

  test("reports an unavailable model without retrying", async function (assert) {
    let requests = 0;
    pretender.post("/doc-categories/indexes/1/unindexed_topics", () =>
      response({ topics: [{ id: 1 }], total_count: 1, per_page: 50 })
    );
    pretender.post("/doc-categories/indexes/1/suggestions", () => {
      requests++;
      return response(422, { errors: ["Model unavailable"] });
    });
    await openSectionReview(this.owner);
    await settled();
    assert.strictEqual(requests, 1);
    assert.dom(".d-modal").includesText("Model unavailable");
    assert.dom(primaryAction).doesNotExist();
  });

  test("offers manual recovery after repeated temporary errors", async function (assert) {
    let requests = 0;
    pretender.post("/doc-categories/indexes/1/unindexed_topics", () => {
      requests++;
      return requests <= 4
        ? response(503, { errors: ["Service unavailable"] })
        : response({ topics: [], total_count: 0, per_page: 50 });
    });
    await openSectionReview(this.owner);
    await settled();
    assert.strictEqual(requests, 4, "retries stop after three attempts");
    assert.dom(primaryAction).hasText("Retry this batch");
    await click(primaryAction);
    assert.strictEqual(requests, 5, "the same review can still finish");
    assert.dom(primaryAction).doesNotExist();
  });

  test("explains when the editor was replaced during a review", async function (assert) {
    const editor = { args: { categoryId: 1 }, allSections: [] };
    const review = Promise.withResolvers();
    pretender.post("/doc-categories/indexes/1/unindexed_topics", () =>
      response({ topics: [{ id: 1 }], total_count: 1, per_page: 50 })
    );
    pretender.post("/doc-categories/indexes/1/suggestions", async () => {
      await review.promise;
      return response({ suggestions: ["Guides"] });
    });
    await render(<template><ModalContainer /></template>);
    this.owner
      .lookup("service:modal")
      .show(OrganizationModal, { model: { editor, mode: "sections" } });
    try {
      await waitUntil(() => find(status)?.textContent.includes("1 of 1"));
      editor.isDestroying = true;
    } finally {
      review.resolve();
      await settled();
    }
    assert.dom("#modal-alert").includesText("The sidebar changed.");
    assert.dom(status).doesNotExist("the stale review stops");
  });
});
