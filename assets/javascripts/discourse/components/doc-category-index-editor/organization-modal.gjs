import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { cancel } from "@ember/runloop";
import Form from "discourse/components/form";
import {
  extractError,
  isRateLimitError,
  rateLimitWaitSeconds,
} from "discourse/lib/ajax-error";
import discourseLater from "discourse/lib/later";
import { and, eq, not, or } from "discourse/truth-helpers";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import dLoadingSpinner from "discourse/ui-kit/helpers/d-loading-spinner";
import { i18n } from "discourse-i18n";
import {
  placementSources,
  popularityProposal,
  topicProposal,
} from "../../lib/sidebar-organization.js";

const RETRY_DELAYS_MS = [1000, 3000, 10_000];

export default class OrganizationModal extends Component {
  @tracked error;
  @tracked proposal;
  @tracked resumeReview;
  @tracked retryStatus;
  @tracked reviewBatch;
  @tracked sources;
  data = {};
  #formApi;
  #missingProposal;
  #snapshot = this.args.model.editor.serializedSections;
  #request = 0;

  constructor() {
    super(...arguments);
    const { editor, mode, placementSections } = this.args.model;
    if (mode === "placements") {
      this.sources = placementSources(editor, placementSections);
      const initialSource =
        this.sources.find((source) => source.id === "missing") ??
        (placementSections && this.sources.length === 1
          ? this.sources[0]
          : null);
      if (!initialSource) {
        this.proposal = { groups: [] };
        return;
      }
      this.data.source = initialSource.id;
      this.load(initialSource);
    } else {
      this.load();
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.resumeReview?.();
  }

  get emptyMessage() {
    if (this.args.model.mode === "placements") {
      if (!this.sources.length) {
        return i18n("doc_categories.organize.no_placements");
      }
      return (
        this.proposal.sourceLabel &&
        i18n("doc_categories.organize.no_placements_from", {
          source: this.proposal.sourceLabel,
        })
      );
    }
    if (this.args.model.mode !== "views") {
      return i18n("doc_categories.organize.no_changes");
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
    if (this.args.model.placementSections) {
      return i18n("doc_categories.organize.placements_for_new_sections");
    }
    return i18n(`doc_categories.organize.${this.args.model.mode}`);
  }

  get showSourcePicker() {
    return this.sources?.some((source) => source.id !== "missing");
  }

  get reviewStatus() {
    const batch = this.reviewBatch;
    if (!batch) {
      return i18n("doc_categories.organize.finding_topics");
    }
    return i18n(
      batch.first === batch.last
        ? "doc_categories.organize.reviewing_topic"
        : "doc_categories.organize.reviewing_topic_range",
      batch
    );
  }

  @action
  changeSource(value, field) {
    field.set(field.name, value);
    const source = this.sources.find((option) => option.id === value);
    if (source) {
      this.load(source);
    }
  }

  @action
  registerForm(api) {
    this.#formApi = api;
  }

  @action
  retry() {
    this.error = undefined;
    this.resumeReview?.();
    this.resumeReview = undefined;
  }

  async load(source) {
    const { editor, mode } = this.args.model;
    const request = ++this.#request;
    const superseded = () => this.isDestroying || request !== this.#request;
    const cancelled = () => superseded() || editor.isDestroying;
    const showBatch = (batch) => {
      this.reviewBatch = batch;
    };
    if (this.resumeReview) {
      this.retry();
    }
    this.proposal = undefined;
    this.error = undefined;
    this.retryStatus = undefined;
    this.reviewBatch = undefined;
    let skipped = 0;
    try {
      const proposal =
        mode === "views"
          ? await popularityProposal(editor)
          : {
              groups: await topicProposal(
                editor,
                mode,
                cancelled,
                source?.section,
                {
                  onReviewBatch: showBatch,
                  onOversizedTopic: () => skipped++,
                  placementSections: this.args.model.placementSections,
                  requestBatch:
                    mode === "add_all"
                      ? undefined
                      : (send) => this.#requestBatch(send, cancelled),
                }
              ),
            };
      if (cancelled()) {
        return;
      }
      proposal.skipped = skipped;
      this.proposal = proposal;
      if (source?.id === "missing") {
        this.#missingProposal = proposal;
      }
      if (source && !proposal.groups.length && !skipped) {
        proposal.sourceLabel = source.label;
        this.sources = this.sources.filter((option) => option !== source);
        if (this.showSourcePicker) {
          this.#formApi?.set("source", null);
        } else if (this.sources.length) {
          this.proposal = this.#missingProposal;
          if (!this.#missingProposal) {
            return this.load(this.sources[0]);
          }
        }
      }
    } catch (error) {
      if (!cancelled()) {
        this.error =
          error instanceof Error ? error.message : extractError(error);
      }
    } finally {
      if (!superseded() && editor.isDestroying) {
        this.resumeReview = undefined;
        this.error = i18n("doc_categories.organize.stale");
      }
    }
  }

  @action
  apply(suggestTopics = false) {
    const { editor, mode } = this.args.model;
    if (editor.isDestroying || this.#snapshot !== editor.serializedSections) {
      this.error = i18n("doc_categories.organize.stale");
      return;
    }
    const addedSections = editor.applyOrganization(mode, this.proposal.groups);
    this.args.closeModal(
      suggestTopics ? { placementSections: addedSections } : undefined
    );
  }

  async #requestBatch(send, cancelled) {
    let attempts = 0;
    for (;;) {
      try {
        return await send();
      } catch (error) {
        const status = error.jqXHR?.status;
        if (
          cancelled() ||
          !(
            status === 0 ||
            status === 408 ||
            status === 429 ||
            status >= 500 ||
            (status === 422 && error.jqXHR.responseJSON?.retryable === true)
          )
        ) {
          throw error;
        }
        const retry = Promise.withResolvers();
        this.resumeReview = retry.resolve;
        let timer;
        if (status === 0 && !navigator.onLine) {
          this.retryStatus = i18n(
            "doc_categories.organize.waiting_for_connection"
          );
          window.addEventListener("online", retry.resolve, { once: true });
        } else if (attempts < RETRY_DELAYS_MS.length) {
          let delay = RETRY_DELAYS_MS[attempts++];
          if (
            isRateLimitError(error) ||
            error.jqXHR.getResponseHeader("Retry-After")
          ) {
            delay = Math.max(delay, rateLimitWaitSeconds(error) * 1000);
          }
          this.retryStatus = i18n("doc_categories.organize.retrying_batch");
          timer = discourseLater(retry.resolve, delay);
        } else {
          this.error =
            status === 0
              ? i18n("doc_categories.organize.review_interrupted")
              : extractError(error);
          attempts = 0;
        }
        await retry.promise;
        cancel(timer);
        window.removeEventListener("online", retry.resolve);
        if (cancelled()) {
          throw error;
        }
        this.resumeReview = undefined;
        this.retryStatus = undefined;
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
        {{#if this.showSourcePicker}}
          <Form
            class="doc-category-organization__source"
            @data={{this.data}}
            @onRegisterApi={{this.registerForm}}
            as |form|
          >
            <form.Field
              @format="full"
              @name="source"
              @onSet={{this.changeSource}}
              @title={{i18n "doc_categories.organize.source"}}
              @type="select"
              as |field|
            >
              <field.Control @includeNone={{false}} as |select|>
                {{#each this.sources as |source|}}
                  <select.Option
                    @value={{source.id}}
                  >{{source.label}}</select.Option>
                {{/each}}
              </field.Control>
            </form.Field>
          </Form>
        {{/if}}
        {{#if this.proposal.skipped}}
          <p class="alert alert-warning">{{i18n
              "doc_categories.organize.oversized_topics"
              count=this.proposal.skipped
            }}</p>
        {{/if}}
        {{#if this.proposal.groups.length}}
          {{#if (eq @model.mode "views")}}
            <p>{{i18n "doc_categories.organize.views_help"}}</p>
          {{/if}}
          <p>{{i18n
              (if
                (eq @model.mode "sections")
                "doc_categories.organize.review_sections"
                "doc_categories.organize.review"
              )
            }}</p>
          {{#each this.proposal.groups as |group|}}
            <h3>
              {{group.label}}
              {{#if (and (eq @model.mode "add_all") (not group.section))}}
                <small class="doc-category-organization__new-section">
                  {{i18n "doc_categories.organize.new_section"}}
                </small>
              {{/if}}
            </h3>
            {{#if group.preview.length}}
              <ol>
                {{#each group.preview as |label|}}<li>{{label}}</li>{{/each}}
              </ol>
            {{/if}}
          {{/each}}
        {{else if this.proposal}}
          {{#if this.emptyMessage}}<p>{{this.emptyMessage}}</p>{{/if}}
        {{else if (or this.resumeReview (not this.error))}}
          {{#if (or (eq @model.mode "sections") (eq @model.mode "placements"))}}
            <div class="doc-category-organization__progress" role="status">
              {{#unless this.error}}{{dLoadingSpinner size="small"}}{{/unless}}
              <span>{{this.reviewStatus}} {{this.retryStatus}}</span>
            </div>
          {{else}}
            {{dLoadingSpinner}}
          {{/if}}
        {{/if}}
      </:body>
      <:footer>
        {{#if (and this.error this.resumeReview)}}
          <DButton
            class="btn-primary"
            @action={{this.retry}}
            @label="doc_categories.organize.retry_batch"
          />
        {{else if this.proposal.groups.length}}
          <DButton
            class="btn-primary"
            @action={{this.apply}}
            @disabled={{this.error}}
            @label={{if
              (eq @model.mode "sections")
              "doc_categories.organize.add_sections"
              "doc_categories.organize.apply"
            }}
          />
          {{#if (eq @model.mode "sections")}}
            <DButton
              class="btn-default"
              @action={{this.apply}}
              @actionParam={{true}}
              @disabled={{this.error}}
              @label="doc_categories.organize.add_sections_and_suggest_topics"
            />
          {{/if}}
        {{/if}}
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
