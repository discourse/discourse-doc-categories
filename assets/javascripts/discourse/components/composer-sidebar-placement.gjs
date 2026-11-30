import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { i18n } from "discourse-i18n";
import { canPlaceTopic, sectionOptions } from "../lib/composer-placement.js";

class PlacementModal extends Component {
  @service siteSettings;

  @tracked choice = this.args.model.choice?.id || "none";
  @tracked title = this.args.model.choice?.title || "";
  data = { section: this.choice, title: this.title };
  options = sectionOptions(
    this.args.model.composer.category.doc_category_index
  );

  get newSection() {
    return this.choice === "new";
  }

  get disabled() {
    return this.newSection && !this.title.trim();
  }

  @action
  setSection(value, field) {
    field.set(field.name, value);
    this.choice = value;
  }

  @action
  setTitle(value, field) {
    field.set(field.name, value);
    this.title = value;
  }

  @action
  apply() {
    this.args.model.composer.set(
      "docSidebarChoice",
      this.choice === "none"
        ? null
        : {
            categoryId: this.args.model.categoryId,
            id: this.choice,
            title: this.title.trim(),
          }
    );
    this.args.closeModal();
  }

  <template>
    <DModal
      @closeModal={{@closeModal}}
      @title={{i18n "doc_categories.placement.title"}}
    >
      <:body>
        <Form @data={{this.data}} as |form|>
          <form.Field
            @name="section"
            @onSet={{this.setSection}}
            @title={{i18n "doc_categories.placement.section"}}
            @type="select"
            as |field|
          >
            <field.Control @includeNone={{false}} as |select|>
              <select.Option @value="none">{{i18n
                  "doc_categories.setup.later"
                }}</select.Option>
              {{#each this.options as |option|}}<select.Option
                  @value={{option.id}}
                >{{option.label}}</select.Option>{{/each}}
              <select.Option @value="new">{{i18n
                  "doc_categories.placement.new"
                }}</select.Option>
              {{#if this.siteSettings.discourse_ai_enabled}}
                {{#if this.options.length}}
                  <select.Option @value="suggest">{{i18n
                      "doc_categories.placement.suggest"
                    }}</select.Option>
                {{/if}}
              {{/if}}
            </field.Control>
          </form.Field>
          {{#if this.newSection}}
            <form.Field
              @name="title"
              @onSet={{this.setTitle}}
              @title={{i18n "doc_categories.placement.name"}}
              @type="input"
              as |field|
            ><field.Control maxlength="255" /></form.Field>
          {{/if}}
        </Form>
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.apply}}
          @disabled={{this.disabled}}
          @label="doc_categories.placement.use"
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}

export default class ComposerSidebarPlacement extends Component {
  @service currentUser;
  @service modal;
  @service siteSettings;

  get visible() {
    return canPlaceTopic(
      this.args.outletArgs.model,
      this.currentUser,
      this.siteSettings
    );
  }

  get choice() {
    const model = this.args.outletArgs.model;
    return model.docSidebarChoice?.categoryId === model.categoryId
      ? model.docSidebarChoice
      : null;
  }

  get label() {
    if (this.choice?.id === "suggest") {
      return i18n("doc_categories.placement.suggest");
    }
    const name =
      this.choice?.id === "new"
        ? this.choice.title
        : sectionOptions(
            this.args.outletArgs.model.category.doc_category_index
          ).find((s) => s.id === this.choice?.id)?.label;
    return name
      ? i18n("doc_categories.placement.selected", { section: name })
      : i18n("doc_categories.placement.title");
  }

  @action
  choose() {
    const composer = this.args.outletArgs.model;
    this.modal.show(PlacementModal, {
      model: { composer, categoryId: composer.categoryId, choice: this.choice },
    });
  }

  <template>
    {{#if this.visible}}
      <DButton
        class="btn-flat btn-small"
        @action={{this.choose}}
        @translatedLabel={{this.label}}
      />
    {{/if}}
  </template>
}
