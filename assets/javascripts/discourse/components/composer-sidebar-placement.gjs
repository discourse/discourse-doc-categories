import Component from "@glimmer/component";
import { on } from "@ember/modifier";
import { action, get } from "@ember/object";
import { service } from "@ember/service";
import { eq } from "discourse/truth-helpers";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import { i18n } from "discourse-i18n";
import {
  canPlaceTopic,
  placementChoice,
  sectionOptions,
} from "../lib/composer-placement.js";

export default class ComposerSidebarPlacement extends Component {
  @service composer;
  @service currentUser;
  @service siteSettings;

  get model() {
    return this.args.outletArgs.model;
  }

  get visible() {
    return canPlaceTopic(this.model, this.currentUser, this.siteSettings);
  }

  get choice() {
    return placementChoice(this.model);
  }

  get options() {
    return sectionOptions(this.model.category.doc_category_index);
  }

  get showNameError() {
    return get(this.composer, "lastValidatedAt") && !this.choice?.title?.trim();
  }

  @action
  selectSection(id) {
    this.model.set(
      "docSidebarChoice",
      id ? { categoryId: this.model.categoryId, id } : null
    );
  }

  @action
  updateTitle(event) {
    this.model.set("docSidebarChoice", {
      ...this.choice,
      title: event.target.value,
    });
  }

  <template>
    {{#if this.visible}}
      <div class="doc-composer-placement">
        <label for="doc-composer-placement-section">{{i18n
            "doc_categories.placement.title"
          }}</label>
        <DNativeSelect
          id="doc-composer-placement-section"
          @nonePlaceholder={{i18n "doc_categories.setup.later"}}
          @onChange={{this.selectSection}}
          @value={{this.choice.id}}
          as |select|
        >
          {{#each this.options as |option|}}
            <select.Option @value={{option.id}}>{{option.label}}</select.Option>
          {{/each}}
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
        </DNativeSelect>
        {{#if (eq this.choice.id "new")}}
          <input
            aria-describedby={{if
              this.showNameError
              "doc-composer-placement-error"
            }}
            aria-invalid={{if this.showNameError "true"}}
            aria-label={{i18n "doc_categories.placement.name"}}
            maxlength="255"
            placeholder={{i18n "doc_categories.placement.name"}}
            required
            type="text"
            value={{this.choice.title}}
            {{on "input" this.updateTitle}}
          />
          {{#if this.showNameError}}
            <span
              class="doc-composer-placement__error"
              id="doc-composer-placement-error"
              role="alert"
            >
              {{i18n "doc_categories.placement.name_required"}}
            </span>
          {{/if}}
        {{/if}}
      </div>
    {{/if}}
  </template>
}
