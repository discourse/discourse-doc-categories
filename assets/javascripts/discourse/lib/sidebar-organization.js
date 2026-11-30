import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";
import { MAX_LINKS_PER_SECTION, MAX_SECTIONS } from "./constants.js";
import { isIndexSection, sectionLinks } from "./doc-index-tree.js";
import {
  draftTopicIds,
  draftTopicReferences,
  fetchUnindexedTopics,
  topicIdFromHref,
} from "./doc-index-unindexed-topics.js";

const SUGGESTION_BATCH_SIZE = 50;

function request(categoryId, action, data) {
  return ajax(`/doc-categories/indexes/${categoryId}/${action}`, {
    type: "POST",
    contentType: "application/json",
    data: JSON.stringify(data),
  });
}

export async function suggestSidebar(categoryId, data) {
  const result = await request(categoryId, "suggestions", data);
  return result.suggestions;
}

function topicId(link) {
  return link.topic_id || topicIdFromHref(link.href);
}

export async function popularityProposal(editor) {
  const ids = [...draftTopicIds(editor.sections)];
  const { views } = await request(editor.args.categoryId, "topic_views", {
    topic_ids: ids,
  });
  const orders = [];
  function rank(items, parent) {
    const ranked = items.map((item, index) => {
      let score;
      if (isIndexSection(item)) {
        score = rank(item.items, item);
      } else {
        score = views[topicId(item)];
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
  rank(editor.sections, null);
  return orders;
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

function appendBulkTopics(topics, created, names, remainingSections) {
  for (const topic of topics) {
    let group = created.at(-1);
    if (!group || group.topics.length === MAX_LINKS_PER_SECTION) {
      if (created.length >= remainingSections) {
        throw new Error(i18n("doc_categories.organize.capacity"));
      }
      group = nextBulkSection(names);
      created.push(group);
    }
    group.topics.push(topic);
  }
}

export async function topicProposal(editor, mode, cancelled, source) {
  const categoryId = editor.args.categoryId;
  const groups = editor.allSections.map((section) => ({
    section,
    label: editor.sectionPath(section),
    room: MAX_LINKS_PER_SECTION - sectionLinks(section).length,
    topics: [],
  }));
  const created = [];
  const references =
    mode === "sections"
      ? { topicIds: [], hrefs: [] }
      : draftTopicReferences(editor.sections);
  const seen = new Set();
  const names = new Set(
    editor.allSections.map((s) => s.title?.trim().toLowerCase())
  );
  const available = groups.filter((g) => g.room > 0 && g.section !== source);
  const sourceTopics = source
    ? sectionLinks(source)
        .map((link) => ({
          id: topicId(link),
          title: link.title || link.href,
          link,
        }))
        .filter((topic) => topic.id)
    : null;
  let page = 0;
  let hasMore;
  do {
    let batch;
    if (sourceTopics) {
      const start = page * SUGGESTION_BATCH_SIZE;
      const end = start + SUGGESTION_BATCH_SIZE;
      batch = {
        topics: sourceTopics.slice(start, end),
        hasMore: end < sourceTopics.length,
      };
    } else {
      batch = await fetchUnindexedTopics(categoryId, { references, page });
    }
    page++;
    if (cancelled()) {
      return [];
    }
    hasMore = batch.hasMore;
    const topics = batch.topics.filter((t) => !seen.has(t.id));
    topics.forEach((t) => seen.add(t.id));
    if (!topics.length) {
      continue;
    }

    if (mode === "add_all") {
      appendBulkTopics(topics, created, names, MAX_SECTIONS - groups.length);
    } else {
      const destinations =
        mode === "sections"
          ? [...groups, ...created]
          : available.filter((g) => g.room > g.topics.length);
      if (
        (mode === "sections" && destinations.length >= MAX_SECTIONS) ||
        (mode === "placements" && !destinations.length)
      ) {
        break;
      }
      const suggestions = await suggestSidebar(categoryId, {
        mode,
        sections: destinations.map((g) => g.label),
        topic_ids: topics.map((t) => t.id),
      });
      if (cancelled()) {
        return [];
      }
      if (mode === "sections") {
        for (const label of suggestions) {
          if (!names.has(label.toLowerCase())) {
            names.add(label.toLowerCase());
            created.push({ label, topics: [] });
          }
        }
      } else {
        const byId = new Map(topics.map((t) => [t.id, t]));
        for (const { topic, section } of suggestions) {
          const group = destinations[section];
          if (group && byId.has(topic) && group.topics.length < group.room) {
            group.topics.push(byId.get(topic));
            byId.delete(topic);
          }
        }
      }
    }
  } while (hasMore);
  return [...created, ...groups.filter((g) => g.topics.length)].map(
    (group) => ({
      ...group,
      links: source && group.topics.map((t) => t.link),
      preview: group.topics.map((t) => t.title),
    })
  );
}
