import { i18n } from "discourse-i18n";
import { suggestSidebar } from "./sidebar-organization.js";

export function canPlaceTopic(model, currentUser, settings) {
  return (
    currentUser?.admin &&
    settings.doc_categories_enabled &&
    model.creatingTopic &&
    !model.unlistTopic &&
    model.category?.doc_index_topic_id === -1
  );
}

export function placementChoice(model) {
  const choice = model.docSidebarChoice;
  if (choice?.id === "new" && !choice.title?.trim()) {
    return null;
  }
  return choice?.categoryId === model.categoryId ? choice : null;
}

export function sectionOptions(sections, parents = []) {
  return (sections ?? []).flatMap((section) => {
    const path = [
      ...parents,
      section.text ||
        i18n(
          "doc_categories.category_settings.sidebar_structure_editor.first_section_no_title"
        ),
    ];
    return [
      { id: String(section.id), label: path.join(" / ") },
      ...sectionOptions(
        section.items?.filter((item) => item.type === "section"),
        path
      ),
    ];
  });
}

export async function preparePlacement(model, container) {
  model.setProperties({
    docSidebarSectionId: null,
    docSidebarNewSection: null,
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
  if (choice.id === "new") {
    model.set("docSidebarNewSection", choice.title.trim());
  } else if (choice.id === "suggest") {
    const options = sectionOptions(model.category.doc_category_index);
    const dialog = container.lookup("service:dialog");
    let match;
    try {
      const [suggestion] = await suggestSidebar(choice.categoryId, {
        mode: "placements",
        sections: options.map((s) => s.label),
        draft: { title: model.title, body: model.reply },
      });
      match = options[suggestion?.section];
    } catch {
      // Publishing remains available when the model cannot suggest a destination.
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
    model.set("docSidebarSectionId", choice.id);
  }
}
