import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";
import { MAX_LINKS_PER_SECTION, MAX_SECTIONS } from "./constants.js";
import { isIndexSection } from "./doc-index-tree.js";
import {
  draftTopicIds,
  draftTopicReferences,
  fetchUnindexedTopics,
  topicIdFromHref,
} from "./doc-index-unindexed-topics.js";

export async function popularityProposal(editor) {
  const ids = [...draftTopicIds(editor.sections)];
  const { views } = await ajax(
    `/doc-categories/indexes/${editor.args.categoryId}/topic_views`,
    {
      type: "POST",
      contentType: "application/json",
      data: JSON.stringify({ topic_ids: ids }),
    }
  );
  const orders = [];
  function rank(items, parent) {
    const ranked = items.map((item, index) => {
      let score;
      if (isIndexSection(item)) {
        score = rank(item.items, item);
      } else {
        score = views[item.topic_id || topicIdFromHref(item.href)];
      }
      return { item, index, score };
    });
    const movable = ranked.filter(
      ({ item, score }) =>
        score !== undefined && (!isIndexSection(item) || item.title?.trim())
    );
    const sorted = movable.slice().sort((a, b) => b.score - a.score);
    if (sorted.some(({ item }, i) => item !== movable[i].item)) {
      const order = Array.from(items);
      movable.forEach(({ index }, i) => (order[index] = sorted[i].item));
      orders.push({
        label: parent
          ? editor.sectionPath(parent)
          : i18n("doc_categories.organize.sidebar"),
        items,
        order,
        preview: order.map(
          (item) => item.title || item.href || editor.sectionPath(item)
        ),
      });
    }
    const scores = ranked.filter(({ score }) => score !== undefined);
    return scores.length
      ? scores.reduce((sum, entry) => sum + entry.score, 0)
      : undefined;
  }
  const totalViews = rank(editor.sections, null);
  return { groups: orders, totalViews };
}

function nextBulkSection(names) {
  const base = i18n(
    "doc_categories.category_settings.sidebar_structure_editor.all_topics_section"
  );
  let label = base;
  let count = 1;
  while (names.has(label.toLowerCase())) {
    label = i18n(
      "doc_categories.category_settings.sidebar_structure_editor.unindexed_topics.numbered_section",
      { title: base, count: ++count }
    );
  }
  names.add(label.toLowerCase());
  return { label, topics: [] };
}

export async function bulkAddProposal(editor, cancelled) {
  const references = draftTopicReferences(editor.sections);
  const seen = new Set();
  const names = new Set(
    editor.allSections.map((section) => section.title?.trim().toLowerCase())
  );
  const remainingSections = MAX_SECTIONS - editor.allSections.length;
  const groups = [];
  let page = 0;
  let hasMore;
  do {
    const batch = await fetchUnindexedTopics(editor.args.categoryId, {
      references,
      page,
    });
    if (cancelled()) {
      return { groups: [] };
    }
    for (const topic of batch.topics) {
      if (seen.has(topic.id)) {
        continue;
      }
      seen.add(topic.id);

      let group = groups.at(-1);
      if (!group || group.topics.length === MAX_LINKS_PER_SECTION) {
        if (groups.length >= remainingSections) {
          throw new Error(i18n("doc_categories.organize.capacity"));
        }
        group = nextBulkSection(names);
        groups.push(group);
      }
      group.topics.push(topic);
    }
    hasMore = batch.hasMore;
    page++;
  } while (hasMore);
  return {
    groups: groups.map((group) => ({
      ...group,
      preview: group.topics.map((topic) => topic.title),
    })),
  };
}
