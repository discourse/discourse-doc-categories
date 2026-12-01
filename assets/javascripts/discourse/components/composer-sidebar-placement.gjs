import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action, get } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import ComboBox from "discourse/select-kit/components/combo-box";
import { i18n } from "discourse-i18n";
import {
  canPlaceTopic,
  placementChoice,
  sectionOptions,
} from "../lib/composer-placement.js";

class SidebarSectionChooser extends ComboBox {
  validateCreate(filter, content) {
    const title = filter.trim();
    if ([...title].length > 255) {
      this.addError(i18n("form_kit.errors.too_long", { count: 255 }));
      return false;
    }
    return (
      title.length > 0 &&
      !content.some(
        (item) => this.getName(item).toLowerCase() === title.toLowerCase()
      )
    );
  }
}

export default class ComposerSidebarPlacement extends Component {
  @service currentUser;
  @service siteSettings;

  @tracked error;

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
    const options = sectionOptions(
      get(this.model.category, "doc_category_index")
    );
    if (this.siteSettings.discourse_ai_enabled && options.length) {
      options.push({
        id: "suggest",
        label: i18n("doc_categories.placement.suggest"),
      });
    }
    if (this.choice?.id === "new") {
      options.push({ id: "new", label: this.choice.title });
    }
    return options;
  }

  get creating() {
    return get(this.model, "docSidebarCreatingIn") === this.model.categoryId;
  }

  get errorMessage() {
    return this.error?.categoryId === this.model.categoryId
      ? this.error?.message
      : null;
  }

  @action
  async selectSection(id, item) {
    const model = this.model;
    const categoryId = model.categoryId;
    this.error = null;

    if (item?.isNew) {
      const stillComposing = () =>
        !this.isDestroying &&
        this.model === model &&
        model.categoryId === categoryId;
      model.set("docSidebarCreatingIn", categoryId);
      try {
        const { section } = await ajax(
          `/doc-categories/indexes/${categoryId}/sections`,
          {
            type: "POST",
            data: { title: item.label.trim() },
          }
        );
        if (!stillComposing()) {
          return;
        }
        const sections = model.category.doc_category_index ?? [];
        if (!sections.some((entry) => entry.id === section.id)) {
          model.category.set("doc_category_index", [...sections, section]);
        }
        id = String(section.id);
      } catch (error) {
        if (stillComposing()) {
          this.error = { categoryId, message: extractError(error) };
        }
        return;
      } finally {
        if (model.docSidebarCreatingIn === categoryId) {
          model.set("docSidebarCreatingIn", null);
        }
      }
    } else if (this.choice?.id === id) {
      return;
    }

    model.set("docSidebarChoice", id ? { categoryId, id } : null);
  }

  <template>
    {{#if this.visible}}
      <div class="doc-composer-placement">
        <SidebarSectionChooser
          class="doc-composer-placement__chooser"
          @content={{this.options}}
          @nameProperty="label"
          @onChange={{this.selectSection}}
          @options={{hash
            allowAny=true
            clearable=true
            disabled=this.creating
            filterable=true
            fullWidthOnMobile=true
            headerAriaLabel=(i18n "doc_categories.placement.optional")
            none="doc_categories.placement.optional"
            triggerOnChangeOnTab=false
          }}
          @value={{this.choice.id}}
        />
        {{#if this.creating}}
          <span role="status">{{i18n
              "doc_categories.placement.creating"
            }}</span>
        {{/if}}
        {{#if this.errorMessage}}
          <span
            class="doc-composer-placement__error"
            role="alert"
          >{{this.errorMessage}}</span>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
