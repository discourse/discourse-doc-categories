import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { extractError } from "discourse/lib/ajax-error";
import { not } from "discourse/truth-helpers";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import dLoadingSpinner from "discourse/ui-kit/helpers/d-loading-spinner";
import { i18n } from "discourse-i18n";
import { bulkAddProposal } from "../../lib/sidebar-organization.js";

export default class AddAllTopicsModal extends Component {
  @tracked error;
  @tracked proposal;
  #snapshot = this.args.model.editor.serializedSections;

  constructor() {
    super(...arguments);
    this.#load();
  }

  @action
  apply() {
    const { editor } = this.args.model;
    if (editor.isDestroying || this.#snapshot !== editor.serializedSections) {
      this.error = i18n("doc_categories.organize.stale");
      return;
    }
    editor.addTopicGroups(this.proposal.groups);
    this.args.closeModal();
  }

  async #load() {
    const { editor } = this.args.model;
    const cancelled = () => this.isDestroying || editor.isDestroying;
    try {
      const proposal = await bulkAddProposal(editor, cancelled);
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
      @title={{i18n "doc_categories.organize.add_all"}}
    >
      <:body>
        {{#if this.proposal.groups.length}}
          <p>{{i18n "doc_categories.organize.review"}}</p>
          {{#each this.proposal.groups as |group|}}
            <h3>
              {{group.label}}
              <small class="doc-category-organization__new-section">
                {{i18n "doc_categories.organize.new_section"}}
              </small>
            </h3>
            <ol>
              {{#each group.topics as |topic|}}<li>{{topic.title}}</li>{{/each}}
            </ol>
          {{/each}}
        {{else if this.proposal}}
          <p>{{i18n "doc_categories.organize.no_missing_topics"}}</p>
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
