import Component from "@glimmer/component";
import { service } from "@ember/service";
import { not } from "discourse/truth-helpers";
import { i18n } from "discourse-i18n";
import DocCategoryIndexTab from "./doc-category-index-tab.gjs";

export default class DocCategoryIndexSettings extends Component {
  static shouldRender({ category, categoryType }, { siteSettings }) {
    return (
      categoryType === "documentation" &&
      category?.categoryTypes?.documentation &&
      siteSettings.doc_categories_index_editor &&
      (!category.id || siteSettings.doc_categories_enabled)
    );
  }

  @service currentUser;

  <template>
    {{#if (not this.currentUser.admin)}}
      <p>{{i18n "doc_categories.setup.admin_only"}}</p>
    {{else if @outletArgs.category.id}}
      <DocCategoryIndexTab
        @category={{@outletArgs.category}}
        @form={{@outletArgs.form}}
        @registerAfterReset={{@outletArgs.registerAfterReset}}
        @registerValidator={{@outletArgs.registerValidator}}
        @transientData={{@outletArgs.transientData}}
      />
    {{else}}
      <@outletArgs.form.Object @name="category_type_settings" as |settings|>
        <settings.Field
          @description={{i18n "doc_categories.setup.sections_help"}}
          @format="full"
          @name="doc_initial_sections"
          @title={{i18n "doc_categories.setup.sections"}}
          @type="textarea"
          as |field|
        >
          <field.Control />
        </settings.Field>
      </@outletArgs.form.Object>
    {{/if}}
  </template>
}
