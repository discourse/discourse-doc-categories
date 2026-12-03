import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat, fn, hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { trackedObject } from "@ember/reactive/collections";
import DMenu from "discourse/float-kit/components/d-menu";
import { and, eq, not, or } from "discourse/truth-helpers";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DReorderableList from "discourse/ui-kit/d-reorderable-list";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import icon from "discourse/ui-kit/helpers/d-icon";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import dDragAndDropTarget from "discourse/ui-kit/modifiers/d-drag-and-drop-target";
import dDragDwell from "discourse/ui-kit/modifiers/d-drag-dwell";
import { i18n } from "discourse-i18n";
import { MAX_LINKS_PER_SECTION } from "../../lib/constants.js";
import {
  isIndexSection,
  sectionLinks,
  topicLinkAttributes,
} from "../../lib/doc-index-tree.js";
import DocCategoryTopicChooser from "../doc-category-topic-chooser.js";
import { IndexEditorLink, LINK_DRAG_TYPE } from "./link.gjs";

/** What a dragged batch selection of sections publishes. */
export const SECTION_DRAG_TYPE = "doc-index-section";

export class IndexEditorSection extends Component {
  @tracked showingTopicChooser = false;

  @tracked topicChooserContent = [];

  /**
   * Held on the section rather than here, so the editor can open one it has
   * just sent a link into. Never serialized: the writer names its fields.
   */
  get collapsed() {
    return !!this.args.section.collapsed;
  }

  set collapsed(value) {
    this.args.section.collapsed = value;
  }

  get linkLimitReached() {
    return this.linkCount >= MAX_LINKS_PER_SECTION;
  }

  get linkLimitMessage() {
    return i18n(
      "doc_categories.category_settings.sidebar_structure_editor.link_limit",
      {
        count: MAX_LINKS_PER_SECTION,
      }
    );
  }

  get linkCount() {
    return sectionLinks(this.args.section).length;
  }

  /**
   * Whether the section's body has to show a drop slot of its own. A section
   * with no links has no row to aim at, so the body is what a batch lands on,
   * and in batch mode the links list that would otherwise mark itself as an
   * empty drop target is switched off. Without a slot the body has no height,
   * leaving a live target nothing can be dropped onto.
   */
  get showsBatchDropSlot() {
    return this.args.batchMode && this.linkCount === 0;
  }

  get hasDuplicateLinks() {
    return sectionLinks(this.args.section).some((link) =>
      this.args.duplicateHrefs?.has(link.href)
    );
  }

  get hasSubsections() {
    return this.args.section.items.some(isIndexSection);
  }

  get isFirstSection() {
    return (
      this.args.isFirstSection?.(this.args.section) && !this.hasSubsections
    );
  }

  get missingTitleError() {
    if (
      this.args.section.focusTitle ||
      this.args.section.title?.trim() ||
      this.isFirstSection
    ) {
      return null;
    }
    return i18n(
      "doc_categories.category_settings.sidebar_structure_editor.validation_empty_section_title"
    );
  }

  get isDuplicateTitle() {
    return this.args.duplicateTitles?.has(
      this.args.section.title?.toLowerCase()
    );
  }

  get canDropBatchSectionsInside() {
    return (
      this.canDropBatchSections() &&
      this.args.canNestSelectedSections(this.args.section)
    );
  }

  @action
  updateTitle(event) {
    this.args.section.title = event.target.value;
    this.args.onChange?.();
  }

  @action
  finishTitle() {
    const section = this.args.section;
    section.focusTitle = false;
    const title = section.title?.trim();
    if (title !== section.title) {
      section.title = title;
      this.args.onChange?.();
    }
  }

  @action
  onTitleKeydown(event) {
    if (event.isComposing) {
      return;
    }
    if (event.key === "Enter") {
      event.preventDefault();
      event.currentTarget.blur();
    } else if (
      event.key === "Escape" &&
      this.args.section.focusTitle &&
      !this.isFirstSection &&
      !this.args.section.title.trim()
    ) {
      event.stopPropagation();
      this.args.onCancelNew?.(this.args.section);
    }
  }

  @action
  toggleCollapsed() {
    this.collapsed = !this.collapsed;
  }

  @action
  canExpandForDrag({ source, element }) {
    return this.collapsed && !source.element.contains(element);
  }

  /**
   * Opens a collapsed section once a drag has dwelled over it, so its rows can
   * be aimed at. Never re-collapsed: the reader was heading in.
   */
  @action
  expandForDrag() {
    this.collapsed = false;
  }

  /** Whether a batch selection of sections may land on this one. */
  @action
  canDropBatchSections() {
    return this.args.batchMode && this.args.batchDragType === "sections";
  }

  /**
   * Whether a batch selection of links may land in this section's body. Only
   * the batch path asks: an ordinary link aims at a row, or at the links list
   * itself when the section has none.
   */
  @action
  canDropBatchLinks() {
    return this.args.batchMode && this.args.batchDragType === "items";
  }

  @action
  onBatchSectionDrop({ position }) {
    this.args.onBatchSectionDrop(this.args.section, position === "before");
  }

  @action
  onBatchSectionDropInside() {
    this.args.onBatchSectionDropInside(this.args.section);
  }

  @action
  onBatchLinkDrop() {
    this.args.onBatchItemDrop(null, this.args.section, false);
  }

  @action
  async addSubsection(closeMenu) {
    await closeMenu();
    this.args.onAddSection(this.args.section);
  }

  @action
  async addManualLink(closeMenu) {
    await closeMenu();
    if (this.linkLimitReached) {
      return;
    }
    this.args.section.items.push(
      trackedObject({
        title: "",
        href: "",
        type: "manual",
        isEditing: true,
      })
    );
    this.collapsed = false;
    this.args.onChange?.();
  }

  @action
  async showTopicChooser(closeMenu) {
    await closeMenu();
    if (this.linkLimitReached) {
      return;
    }
    this.showingTopicChooser = true;
    this.collapsed = false;
  }

  @action
  onAddTopic(topicId, topic) {
    if (!topic || this.linkLimitReached) {
      return;
    }
    this.args.section.items.push(
      trackedObject({
        ...topicLinkAttributes(topic),
        isEditing: true,
      })
    );
    this.topicChooserContent = [];
    this.showingTopicChooser = false;
    this.args.onChange?.();
  }

  @action
  cancelTopicChooser() {
    this.showingTopicChooser = false;
  }

  @action
  async reviewUnindexedTopics(closeMenu) {
    await closeMenu();
    this.args.onReviewUnindexedTopics?.(this.args.section);
  }

  @action
  removeLink(link) {
    const idx = this.args.section.items.indexOf(link);
    if (idx !== -1) {
      this.args.section.items.splice(idx, 1);
    }
    this.args.onChange?.();
  }

  @action
  itemLabel(item) {
    if (isIndexSection(item)) {
      return this.args.sectionLabel(item);
    }
    return (
      item.title ||
      i18n(
        "doc_categories.category_settings.sidebar_structure_editor.link_title_placeholder"
      )
    );
  }

  /**
   * The row class, carrying the duplicate mark. On the row element rather than
   * inside it, because that element is the list's and the mark applies to the
   * whole row.
   */
  @action
  itemRowClass(link) {
    if (isIndexSection(link)) {
      return "doc-category-index-editor__section-row";
    }
    return this.args.duplicateHrefs?.has(link.href)
      ? "doc-category-index-editor__link --duplicate"
      : "doc-category-index-editor__link";
  }

  @action
  removeItem(item) {
    return isIndexSection(item)
      ? this.args.onRemoveSection(item)
      : this.removeLink(item);
  }

  <template>
    {{! The row element belongs to the list: it carries the drag registration,
        the class and the keyed identity, and this fills it. }}
    {{#if @batchMode}}
      <label class="doc-category-index-editor__batch-checkbox">
        <input
          aria-label={{i18n
            "doc_categories.category_settings.sidebar_structure_editor.select_section"
            section=(@sectionLabel @section)
          }}
          checked={{@isSectionSelected @section}}
          type="checkbox"
          {{on "click" (fn @toggleSectionSelection @section)}}
        />
      </label>
    {{/if}}

    <div
      aria-label={{@section.title}}
      class={{dConcatClass
        "doc-category-index-editor__section"
        (if (@isSectionSelected @section) "--selected")
        (if this.missingTitleError "--error")
      }}
      data-doc-index-section={{@sectionUid}}
      role="group"
      {{! A batch selection of sections lands here rather than on the row: the
            row belongs to the list, which is switched off in batch mode. }}
      {{dDragAndDropTarget
        accepts=SECTION_DRAG_TYPE
        acceptsSelf=false
        canDrop=this.canDropBatchSections
        onDrop=this.onBatchSectionDrop
      }}
      {{! A collapsed section has no rows on screen to aim at, so a link held
            over it opens it. The dwell owns the wait and the cancelling. }}
      {{dDragDwell
        types=@group.token
        canDwell=this.canExpandForDrag
        onDwell=this.expandForDrag
      }}
    >
      <div class="doc-category-index-editor__section-header">
        <DButton
          class="btn-flat btn-small doc-category-index-editor__collapse-btn"
          @action={{this.toggleCollapsed}}
          @ariaControls={{concat @sectionUid "-body"}}
          @ariaExpanded={{not this.collapsed}}
          @icon={{if this.collapsed "angle-right" "angle-down"}}
          @translatedAriaLabel={{i18n
            (if
              this.collapsed
              "doc_categories.category_settings.sidebar_structure_editor.expand_section"
              "doc_categories.category_settings.sidebar_structure_editor.collapse_section"
            )
            section=(@sectionLabel @section)
          }}
        />

        <div class="doc-category-index-editor__section-title-field">
          <input
            aria-describedby={{if
              this.missingTitleError
              (concat @sectionUid "-title-error")
              (if this.isDuplicateTitle (concat @sectionUid "-duplicate-title"))
            }}
            aria-invalid={{if this.missingTitleError "true"}}
            aria-label={{i18n
              "doc_categories.category_settings.sidebar_structure_editor.section_title_placeholder"
            }}
            class="doc-category-index-editor__section-title"
            placeholder={{if
              this.isFirstSection
              (i18n
                "doc_categories.category_settings.sidebar_structure_editor.optional_section_title"
              )
              (i18n
                "doc_categories.category_settings.sidebar_structure_editor.section_title_placeholder"
              )
            }}
            readonly={{@batchMode}}
            type="text"
            value={{@section.title}}
            {{(if @section.focusTitle dAutoFocus) preventScroll=false}}
            {{on "blur" this.finishTitle}}
            {{on "input" this.updateTitle}}
            {{on "keydown" this.onTitleKeydown}}
          />
          {{#if (or this.isDuplicateTitle @controls.remove)}}
            <div class="doc-category-index-editor__field-actions">
              {{#if this.isDuplicateTitle}}
                <span
                  class="doc-category-index-editor__duplicate-icon"
                  id={{concat @sectionUid "-duplicate-title"}}
                  title={{i18n
                    "doc_categories.category_settings.sidebar_structure_editor.duplicate_title_warning"
                  }}
                >
                  {{icon "triangle-exclamation"}}
                </span>
              {{/if}}
              {{#if @controls.remove}}
                <@controls.remove />
              {{/if}}
            </div>
          {{/if}}
        </div>

        {{#if this.collapsed}}
          {{#if this.hasDuplicateLinks}}
            <span
              class="doc-category-index-editor__duplicate-icon"
              title={{i18n
                "doc_categories.category_settings.sidebar_structure_editor.duplicate_warning"
              }}
            >
              {{icon "triangle-exclamation"}}
            </span>
          {{/if}}
          <span class="doc-category-index-editor__link-count">
            {{this.linkCount}}
          </span>
        {{/if}}

        {{#if @controls.handle}}
          <@controls.handle class="doc-category-index-editor__move-section" />
        {{/if}}
        {{#if @batchMode}}
          <div class="doc-category-index-editor__batch-section-actions">
            <DButton
              class="btn-flat btn-small"
              @action={{fn @selectAllInSection @section}}
              @icon="check-double"
              @title="doc_categories.category_settings.sidebar_structure_editor.batch_select_all"
            />
            <DButton
              class="btn-flat btn-small"
              @action={{fn @clearAllInSection @section}}
              @icon="eraser"
              @title="doc_categories.category_settings.sidebar_structure_editor.batch_clear_selection"
            />
          </div>
        {{/if}}
      </div>

      {{#if this.missingTitleError}}
        <div
          class="doc-category-index-editor__validation-error"
          id={{concat @sectionUid "-title-error"}}
        >
          {{icon "triangle-exclamation"}}
          {{this.missingTitleError}}
        </div>
      {{/if}}

      {{! A batch selection lands in the section as a whole; a single link
            aims at a row, or at the links list itself when there are none.
            Fixed to `before` rather than left to resolve, so the whole body
            reads as the target while the line stays where the links will go. }}
      <div
        aria-hidden={{if this.collapsed "true"}}
        class={{dConcatClass
          "doc-category-index-editor__section-body"
          (if this.collapsed "--collapsed")
          (if this.showsBatchDropSlot "--batch-drop-slot")
        }}
        id={{concat @sectionUid "-body"}}
        {{dDragAndDropTarget
          accepts=LINK_DRAG_TYPE
          position="before"
          canDrop=this.canDropBatchLinks
          onDrop=this.onBatchLinkDrop
        }}
      >
        {{! Rendered even while collapsed, so the section stays a registered
              member of the group and keeps standing as a destination in every
              other section's move menu. The body is what hides it. }}
        {{#if this.canDropBatchSectionsInside}}
          <div
            class="doc-category-index-editor__batch-section-drop"
            {{dDragAndDropTarget
              accepts=SECTION_DRAG_TYPE
              position="inside"
              onDrop=this.onBatchSectionDropInside
            }}
          >
            {{i18n
              "doc_categories.category_settings.sidebar_structure_editor.drop_sections_inside"
            }}
          </div>
        {{/if}}
        <div class="doc-category-index-editor__links">
          <DReorderableList
            class="doc-category-index-editor__link-list"
            @controls="manual"
            @disabled={{@batchMode}}
            @group={{@group}}
            @items={{@section.items}}
            @itemTag="div"
            @label={{this.itemLabel}}
            @listId={{@sectionUid}}
            @listLabel={{@sectionPath @section}}
            @onRemove={{this.removeItem}}
            @rowClass={{this.itemRowClass}}
            @tag="div"
          >
            <:row as |item controls|>
              {{#if (isIndexSection item)}}
                {{yield item controls}}
              {{else}}
                <IndexEditorLink
                  @batchMode={{@batchMode}}
                  @categoryId={{@categoryId}}
                  @controls={{controls}}
                  @duplicateHrefs={{@duplicateHrefs}}
                  @isBatchDraggingItems={{and
                    @isBatchDragging
                    (eq @batchDragType "items")
                  }}
                  @isSelected={{@isItemSelected item}}
                  @link={{item}}
                  @onBatchItemDrop={{@onBatchItemDrop}}
                  @onChange={{@onChange}}
                  @onToggleSelection={{fn @toggleItemSelection item}}
                  @searchFilters={{@searchFilters}}
                  @section={{@section}}
                />
              {{/if}}
            </:row>
          </DReorderableList>

          {{#if
            (and
              this.showingTopicChooser
              (not this.collapsed)
              (not @batchMode)
              (not this.linkLimitReached)
            )
          }}
            <div class="doc-category-index-editor__inline-topic-chooser">
              <DocCategoryTopicChooser
                @content={{this.topicChooserContent}}
                @onChange={{this.onAddTopic}}
                @options={{hash
                  additionalFilters=@searchFilters
                  docCategoryId=@categoryId
                  expandedOnInsert=true
                  none="doc_categories.category_settings.sidebar_structure_editor.select_topic"
                }}
                @value={{null}}
              />
              <DButton
                class="btn-flat btn-small"
                @action={{this.cancelTopicChooser}}
                @icon="xmark"
                @title="cancel"
              />
            </div>
          {{/if}}
        </div>

        {{#unless this.collapsed}}
          {{#unless @batchMode}}
            <div class="doc-category-index-editor__section-actions">
              <DMenu
                @icon="plus"
                @identifier="section-add-menu"
                @label={{i18n
                  "doc_categories.category_settings.sidebar_structure_editor.add_menu.label"
                }}
                @placement="bottom-start"
                @triggerClass="btn-default btn-small"
              >
                <:content as |menu|>
                  <DDropdownMenu as |dropdown|>
                    <dropdown.item>
                      <DButton
                        class="btn-transparent doc-category-index-editor__add-topic"
                        @action={{fn this.showTopicChooser menu.close}}
                        @disabled={{this.linkLimitReached}}
                        @icon="file"
                        @label="doc_categories.category_settings.sidebar_structure_editor.add_menu.topic"
                      />
                    </dropdown.item>
                    <dropdown.item>
                      <DButton
                        class="btn-transparent doc-category-index-editor__add-link"
                        @action={{fn this.addManualLink menu.close}}
                        @disabled={{this.linkLimitReached}}
                        @icon="link"
                        @label="doc_categories.category_settings.sidebar_structure_editor.add_menu.link"
                      />
                    </dropdown.item>
                    {{#if (@canAddChild @section)}}
                      <dropdown.item>
                        <DButton
                          class="btn-transparent doc-category-index-editor__add-subsection"
                          @action={{fn this.addSubsection menu.close}}
                          @disabled={{@sectionLimitReached}}
                          @icon="folder"
                          @label="doc_categories.category_settings.sidebar_structure_editor.add_menu.subsection"
                        />
                      </dropdown.item>
                    {{/if}}
                    {{#if @onReviewUnindexedTopics}}
                      <dropdown.divider />
                      <dropdown.item>
                        <DButton
                          class="btn-transparent doc-category-index-editor__review-section-topics"
                          @action={{fn this.reviewUnindexedTopics menu.close}}
                          @icon="list-check"
                          @label="doc_categories.category_settings.sidebar_structure_editor.add_missing_topics"
                        />
                      </dropdown.item>
                    {{/if}}
                  </DDropdownMenu>
                </:content>
              </DMenu>
              {{#if @isAutoIndexSection}}
                <span class="doc-category-index-editor__capacity-message">
                  {{i18n
                    "doc_categories.category_settings.sidebar_structure_editor.automatic_section_placement"
                  }}
                </span>
              {{/if}}
              {{#if this.linkLimitReached}}
                <span class="doc-category-index-editor__capacity-message">
                  {{this.linkLimitMessage}}
                </span>
              {{/if}}
            </div>
          {{/unless}}
        {{/unless}}
      </div>
    </div>
  </template>
}
