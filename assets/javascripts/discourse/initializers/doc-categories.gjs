import { schedule } from "@ember/runloop";
import { withPluginApi } from "discourse/lib/plugin-api";
import DiscourseURL from "discourse/lib/url";
import { i18n } from "discourse-i18n";
import ComposerSidebarPlacement from "../components/composer-sidebar-placement.gjs";
import DocCategoryIndexSettings from "../components/doc-category-index-settings.gjs";
import DocCategorySettingsForm from "../components/doc-category-settings-form.gjs";
import DocSimpleModeToggle from "../components/doc-simple-mode-toggle.gjs";
import DocUpdatedHeaderCell from "../components/doc-updated-header-cell.gjs";
import { preparePlacement } from "../lib/composer-placement.js";
import DocCategorySidebarPanel from "../lib/doc-category-sidebar-panel.js";
import {
  attachNewPostInterceptor,
  collapseStream,
  getState,
  inDocSimpleMode,
} from "../lib/simple-mode.js";
import { SIDEBAR_DOCS_PANEL } from "../services/doc-category-sidebar.js";

export default {
  name: "doc-categories",
  initialize(container) {
    const docSidebar = container.lookup("service:doc-category-sidebar");
    const siteSettings = container.lookup("service:site-settings");

    withPluginApi((api) => {
      const currentUser = api.getCurrentUser();
      if (currentUser?.admin) {
        api.setAdminPluginIcon("discourse-doc-categories", "folder");
        api.renderInOutlet(
          "after-title-and-category",
          ComposerSidebarPlacement
        );
        api.addModelField("composer", "docSidebarChoice");
        api.serializeToDraft("docSidebarChoice");
        api.serializeOnUpdate(
          "doc_sidebar_placement",
          "docSidebarEditPlacement"
        );
        api.serializeOnCreate("doc_sidebar_section_id", "docSidebarSectionId");
        api.serializeOnCreate(
          "doc_sidebar_new_section",
          "docSidebarNewSection"
        );
        api.composerBeforeSave(function () {
          return this._super(...arguments).then(() =>
            preparePlacement(this, container)
          );
        });
        api.onAppEvent("topic:created", (_post, composer) =>
          composer.set("docSidebarChoice", null)
        );
      }
      api.registerOnBeforeCategoryTypesChange(
        async ({ nextTypes, previousTypes, category, form }) => {
          if (
            !api.getCurrentUser()?.admin ||
            !category.id ||
            category.categoryTypes?.documentation ||
            category.doc_index_topic_id > 0 ||
            !category.topic_count
          ) {
            return true;
          }
          const includesDocs = (types) =>
            types.some((type) => type.id === "documentation");
          if (includesDocs(nextTypes) !== includesDocs(previousTypes)) {
            const addTopics =
              includesDocs(nextTypes) &&
              (await container.lookup("service:dialog").confirm({
                message: i18n("doc_categories.setup.include_topics"),
                confirmButtonLabel: "doc_categories.setup.add_all",
                cancelButtonLabel: "doc_categories.setup.later",
              }));
            await form.set(
              "category_type_settings.doc_include_topics",
              !!addTopics
            );
          }
          return true;
        }
      );
      api.registerCategorySaveProperty("doc_index_topic_id");
      api.registerCategorySaveProperty("doc_index_revision");
      api.registerCategorySaveProperty("doc_index_sections");
      api.renderInOutlet(
        "edit-category-type-settings",
        DocCategoryIndexSettings
      );
      api.renderInOutlet("category-custom-settings", DocCategorySettingsForm);
      api.addSidebarPanel(DocCategorySidebarPanel);
      api.registerValueTransformer("sidebar-panel", ({ value }) =>
        docSidebar.editorPreview?.sections ? SIDEBAR_DOCS_PANEL : value
      );

      api.registerBehaviorTransformer(
        "post-stream-update-from-json",
        ({ next, context }) => {
          next();

          const { postStream } = context;
          if (!inDocSimpleMode(siteSettings, postStream.topic?.category)) {
            return;
          }

          attachNewPostInterceptor(postStream);
          const state = getState(postStream);

          if (state.expanded === undefined) {
            // First load for this postStream. When the user navigated directly
            // to a reply URL (e.g., /t/slug/id/4), start expanded so they see
            // the full thread.
            const enteredOnReply =
              postStream.loadingNearPost != null &&
              postStream.loadingNearPost > 1;
            state.expanded = enteredOnReply;
          }

          if (!state.expanded) {
            collapseStream(postStream);
          }
        }
      );

      api.registerValueTransformer(
        "topic-list-columns",
        ({ value: columns, context }) => {
          if (!inDocSimpleMode(siteSettings, context.category)) {
            return columns;
          }
          columns.delete("posters");
          columns.delete("replies");
          columns.delete("views");
          columns.replace("activity", { header: DocUpdatedHeaderCell });
          return columns;
        }
      );

      api.registerValueTransformer(
        "topic-list-class",
        ({ value: classes, context }) => {
          if (!inDocSimpleMode(siteSettings, context.category)) {
            return classes;
          }
          classes.push("doc-simple-mode");
          return classes;
        }
      );

      api.registerValueTransformer(
        "more-topics-tabs",
        ({ value: tabs, context }) => {
          if (!inDocSimpleMode(siteSettings, context.topic?.category)) {
            return tabs;
          }
          return tabs.filter((tab) => tab.id !== "suggested-topics");
        }
      );

      // Own replies should be visible immediately rather than flashing and
      // then getting swallowed back behind "Show xx comments". While
      // collapsed, the stream only has the OP loaded, so committing a reply
      // several posts ahead (post_number-wise) leaves a gap of un-fetched
      // posts between the OP and the new reply. Force an authoritative
      // reload of that window instead of trying to reconstruct it locally.
      api.onAppEvent("post:created", async (post) => {
        const postStream =
          post.topic?.postStream ??
          container.lookup("controller:topic")?.model?.postStream;
        if (
          !postStream ||
          !inDocSimpleMode(siteSettings, postStream.topic?.category)
        ) {
          return;
        }

        const state = getState(postStream);
        if (state.expanded === false) {
          const index = postStream.posts.indexOf(post);
          const previousPost = index > 0 ? postStream.posts[index - 1] : null;
          const hasGap =
            previousPost && post.post_number > previousPost.post_number + 1;

          state.hiddenIds = [];
          state.hiddenCount = 0;
          state.expanded = true;

          if (hasGap) {
            await postStream.refresh({
              nearPost: post.post_number,
              forceLoad: true,
            });
          }
        }

        schedule("afterRender", () => {
          DiscourseURL.jumpToPost(post.post_number, { jumpEnd: true });
        });
      });

      api.renderAfterWrapperOutlet("post-links", DocSimpleModeToggle);
    });
  },
};
