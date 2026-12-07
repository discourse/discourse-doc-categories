import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { extractError } from "discourse/lib/ajax-error";
import { eq, not } from "discourse/truth-helpers";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import dLoadingSpinner from "discourse/ui-kit/helpers/d-loading-spinner";
import { i18n } from "discourse-i18n";
import {
  bulkAddProposal,
  popularityProposal,
} from "../../lib/sidebar-organization.js";

export default class OrganizationModal extends Component {
  @tracked error;
  @tracked proposal;
  #snapshot = this.args.model.editor.serializedSections;

  constructor() {
    super(...arguments);
    this.#load();
  }

  get emptyMessage() {
    if (this.args.model.mode === "add_all") {
      return i18n("doc_categories.organize.no_missing_topics");
    }
    if (this.proposal.totalViews === undefined) {
      return i18n("doc_categories.organize.views_unavailable");
    }
    return i18n(
      this.proposal.totalViews === 0
        ? "doc_categories.organize.views_zero"
        : "doc_categories.organize.views_sorted"
    );
  }

  get title() {
    return i18n(`doc_categories.organize.${this.args.model.mode}`);
  }

  @action
  apply() {
    const { editor, mode } = this.args.model;
    if (editor.isDestroying || this.#snapshot !== editor.serializedSections) {
      this.error = i18n("doc_categories.organize.stale");
      return;
    }
    editor.applyOrganization(mode, this.proposal.groups);
    this.args.closeModal();
  }

  async #load() {
    const { editor, mode } = this.args.model;
    const cancelled = () => this.isDestroying || editor.isDestroying;
    try {
      const proposal =
        mode === "views"
          ? await popularityProposal(editor)
          : await bulkAddProposal(editor, cancelled);
      if (!cancelled()) {
        this.proposal = proposal;
      }
    } catch (error) {
      if (!cancelled()) {
        this.error =
          error instanceof Error ? error.message : extractError(error);
      }
    } finally {
      if (!this.isDestroying && editor.isDestroying) {
        this.error = i18n("doc_categories.organize.stale");
      }
    }
  }

  <template>
    <DModal
      @closeModal={{@closeModal}}
      @flash={{this.error}}
      @flashType="error"
      @title={{this.title}}
    >
      <:body>
        {{#if this.proposal.groups.length}}
          {{#if (eq @model.mode "views")}}
            <p>{{i18n "doc_categories.organize.views_help"}}</p>
          {{/if}}
          <p>{{i18n "doc_categories.organize.review"}}</p>
          {{#each this.proposal.groups as |group|}}
            <h3>
              {{group.label}}
              {{#if (eq @model.mode "add_all")}}
                <small class="doc-category-organization__new-section">
                  {{i18n "doc_categories.organize.new_section"}}
                </small>
              {{/if}}
            </h3>
            <ol>
              {{#each group.preview as |label|}}<li>{{label}}</li>{{/each}}
            </ol>
          {{/each}}
        {{else if this.proposal}}
          <p>{{this.emptyMessage}}</p>
        {{else if (not this.error)}}
          {{dLoadingSpinner}}
        {{/if}}
      </:body>
      <:footer>
        {{#if this.proposal.groups.length}}
          <DButton
            class="btn-primary"
            @action={{this.apply}}
            @disabled={{this.error}}
            @label="doc_categories.organize.apply"
          />
        {{/if}}
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
