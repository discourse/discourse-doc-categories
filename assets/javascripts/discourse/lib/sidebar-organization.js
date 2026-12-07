import { i18n } from "discourse-i18n";
import { MAX_LINKS_PER_SECTION, MAX_SECTIONS } from "./constants.js";
import {
  draftTopicReferences,
  fetchUnindexedTopics,
} from "./doc-index-unindexed-topics.js";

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
  return { groups };
}
