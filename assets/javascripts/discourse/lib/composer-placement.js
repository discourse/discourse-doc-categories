import { i18n } from "discourse-i18n";
import { MAX_LINKS_PER_SECTION } from "./constants.js";
import { topicIdFromHref } from "./doc-index-unindexed-topics.js";
import {
  sidebarSuggestionsAvailable,
  suggestSidebar,
} from "./sidebar-organization.js";

export function canPlaceTopic(model, currentUser, settings) {
  return (
    currentUser?.admin &&
    settings.doc_categories_enabled &&
    (model.creatingTopic ||
      (model.editingFirstPost &&
        model.topic?.visible &&
        !model.topic.is_shared_draft)) &&
    !model.unlistTopic &&
    model.category?.doc_index_topic_id === -1
  );
}

export function placementChoice(model) {
  const choice = model.docSidebarChoice;
  if (choice?.id === "new" && !choice.title?.trim()) {
    return null;
  }
  return choice?.categoryId === model.categoryId &&
    choice?.topicId === (model.editingFirstPost ? model.topic.id : undefined)
    ? choice
    : null;
}

export function sectionOptions(sections, topicId, parents = []) {
  return (sections ?? []).flatMap((section) => {
    const sectionName =
      section.text ||
      i18n(
        "doc_categories.category_settings.sidebar_structure_editor.first_section_no_title"
      );
    const parent = parents.at(-1);
    const items = section.items ?? section.links ?? [];
    const current =
      !!topicId &&
      items.some(
        (item) =>
          item.type !== "section" &&
          (item.topic_id ?? topicIdFromHref(item.href)) === topicId
      );
    const option = {
      id: String(section.id),
      sectionName,
      label: parent ? `${parent.label} / ${sectionName}` : sectionName,
      parents,
      current,
    };
    const children =
      section.items?.filter((item) => item.type === "section") ?? [];
    const linkCount =
      section.links?.length ?? (section.items?.length ?? 0) - children.length;
    const options = sectionOptions(children, topicId, [...parents, option]);
    if (current || (!section.full && linkCount < MAX_LINKS_PER_SECTION)) {
      options.unshift(option);
    }
    return options;
  });
}

export async function preparePlacement(model, container) {
  model.setProperties({
    docSidebarSectionId: null,
    docSidebarNewSection: null,
    docSidebarEditPlacement: undefined,
  });
  if (
    !canPlaceTopic(
      model,
      container.lookup("service:current-user"),
      container.lookup("service:site-settings")
    )
  ) {
    return;
  }
  const choice = placementChoice(model);
  if (!choice) {
    return;
  }
  if (model.editingFirstPost) {
    model.set("docSidebarEditPlacement", {
      category_id: model.categoryId,
      from_section_id: choice.fromSectionId,
      section_id: choice.id === "new" ? null : choice.id,
      new_section: choice.id === "new" ? choice.title : null,
    });
    return;
  }
  if (choice.id === "new") {
    model.set("docSidebarNewSection", choice.title.trim());
  } else if (choice.id === "suggest") {
    const dialog = container.lookup("service:dialog");
    if (!sidebarSuggestionsAvailable()) {
      await dialog.alert(i18n("doc_categories.placement.ai_unavailable"));
      return;
    }
    const options = sectionOptions(model.category.doc_category_index);
    if (!options.length) {
      await dialog.alert(i18n("doc_categories.placement.no_suggestion"));
      return;
    }
    let match;
    try {
      const [suggestion] = await suggestSidebar(choice.categoryId, {
        mode: "placements",
        sections: options.map((s) => s.label),
        draft: { title: model.title, body: model.reply },
      });
      match = options[suggestion?.section];
    } catch {
      await dialog.alert(i18n("doc_categories.placement.ai_unavailable"));
      return;
    }
    if (!match) {
      await dialog.alert(i18n("doc_categories.placement.no_suggestion"));
    } else if (
      await dialog.confirm({
        message: i18n("doc_categories.placement.confirm", {
          section: match.label,
        }),
        confirmButtonLabel: "doc_categories.placement.publish_in_section",
        cancelButtonLabel: "doc_categories.placement.publish_only",
      })
    ) {
      model.set("docSidebarSectionId", match.id);
    }
  } else {
    if (
      sectionOptions(model.category.doc_category_index).some(
        (section) => section.id === choice.id
      )
    ) {
      model.set("docSidebarSectionId", choice.id);
    } else {
      await container
        .lookup("service:dialog")
        .alert(i18n("doc_categories.placement.section_unavailable"));
    }
  }
}
