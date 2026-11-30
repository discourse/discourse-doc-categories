import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import { extractError } from "discourse/lib/ajax-error";
import { eq } from "discourse/truth-helpers";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import dLoadingSpinner from "discourse/ui-kit/helpers/d-loading-spinner";
import { i18n } from "discourse-i18n";
import { sectionLinks } from "../../lib/doc-index-tree.js";
import {
  popularityProposal,
  topicProposal,
} from "../../lib/sidebar-organization.js";

export default class OrganizationModal extends Component {
  @tracked groups;
  @tracked error;
  data = { source: "missing" };
  #snapshot = this.args.model.editor.serializedSections;
  #request = 0;

  constructor() {
    super(...arguments);
    this.load();
  }

  get loaded() {
    return this.groups !== undefined;
  }

  get sources() {
    const { editor } = this.args.model;
    return editor.allSections
      .filter((section) => sectionLinks(section).length)
      .map((section, index) => ({
        id: String(index),
        label: editor.sectionPath(section),
        section,
      }));
  }

  get title() {
    return i18n(`doc_categories.organize.${this.args.model.mode}`);
  }

  @action
  changeSource(value, field) {
    field.set(field.name, value);
    this.load(this.sources.find((option) => option.id === value)?.section);
  }

  async load(source) {
    const { editor, mode } = this.args.model;
    const request = ++this.#request;
    const cancelled = () =>
      this.isDestroying || editor.isDestroying || request !== this.#request;
    this.groups = undefined;
    this.error = undefined;
    try {
      const groups =
        mode === "views"
          ? await popularityProposal(editor)
          : await topicProposal(editor, mode, cancelled, source);
      if (!cancelled()) {
        this.groups = groups;
      }
    } catch (error) {
      if (!cancelled()) {
        this.error =
          error instanceof Error ? error.message : extractError(error);
      }
    }
  }

  @action
  apply() {
    const { editor, mode } = this.args.model;
    if (editor.isDestroying || this.#snapshot !== editor.serializedSections) {
      this.error = i18n("doc_categories.organize.stale");
      return;
    }
    editor.applyOrganization(mode, this.groups);
    this.args.closeModal();
  }

  <template>
    <DModal
      @closeModal={{@closeModal}}
      @flash={{this.error}}
      @flashType="error"
      @title={{this.title}}
    >
      <:body>
        {{#if (eq @model.mode "placements")}}
          <Form @data={{this.data}} as |form|>
            <form.Field
              @name="source"
              @onSet={{this.changeSource}}
              @title={{i18n "doc_categories.organize.source"}}
              @type="select"
              as |field|
            >
              <field.Control @includeNone={{false}} as |select|>
                <select.Option @value="missing">{{i18n
                    "doc_categories.organize.missing"
                  }}</select.Option>
                {{#each this.sources as |source|}}
                  <select.Option @value={{source.id}}>{{i18n
                      "doc_categories.organize.from_section"
                      section=source.label
                    }}</select.Option>
                {{/each}}
              </field.Control>
            </form.Field>
          </Form>
        {{/if}}
        {{#if this.groups.length}}
          {{#if (eq @model.mode "views")}}
            <p>{{i18n "doc_categories.organize.views_help"}}</p>
          {{/if}}
          <p>{{i18n "doc_categories.organize.review"}}</p>
          {{#each this.groups as |group|}}
            <h3>{{group.label}}</h3>
            {{#if group.preview.length}}
              <ol>
                {{#each group.preview as |label|}}<li>{{label}}</li>{{/each}}
              </ol>
            {{/if}}
          {{/each}}
        {{else if this.loaded}}
          <p>{{i18n "doc_categories.organize.no_changes"}}</p>
        {{else}}{{#unless this.error}}
            {{dLoadingSpinner}}
          {{/unless}}{{/if}}
      </:body>
      <:footer>
        {{#if this.groups.length}}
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
