# frozen_string_literal: true

RSpec.describe DocCategories::PlaceTopic do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:category_id) }

    it "requires an unambiguous destination" do
      contract = described_class.new(category_id: 1, new_section: "Guides", section_id: 2)
      expect(contract).to be_invalid
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:category)
    fab!(:index) { Fabricate(:doc_categories_index, category:, index_topic_id: -1) }
    fab!(:topic) { Fabricate(:topic_with_op, category:) }
    fab!(:destination) { Fabricate(:doc_categories_sidebar_section, index:) }

    let(:params) { { category_id: category.id, section_id: destination.id } }
    let(:dependencies) do
      { guardian: acting_user.guardian, topic:, destination_category_id: category.id }
    end
    let(:messages) { MessageBus.track_publish("/categories") { result } }

    before { SiteSetting.doc_categories_enabled = true }

    context "when a section ID is malformed" do
      let(:params) { super().merge(section_id: "#{destination.id}invalid") }

      it { is_expected.to fail_a_contract }
    end

    context "when the category no longer exists" do
      let(:params) { super().merge(category_id: -1) }

      it { is_expected.to fail_to_find_a_model(:category) }
    end

    context "when the user cannot manage the category sidebar" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_edit_index) }
    end

    context "when the destination is in another category" do
      fab!(:other_category, :category)
      let(:dependencies) { super().merge(destination_category_id: other_category.id) }

      it { is_expected.to fail_a_policy(:category_matches) }
    end

    context "when the topic is hidden" do
      before { topic.update!(visible: false) }

      it { is_expected.to fail_a_policy(:topic_eligible) }
    end

    context "when the selected section is in a different index" do
      fab!(:other_section, :doc_categories_sidebar_section)
      let(:params) { super().merge(section_id: other_section.id) }

      it { is_expected.to fail_to_find_a_model(:destination) }
    end

    context "when the requested root section cannot be created" do
      let(:params) { { category_id: category.id, new_section: ["Guides"] } }

      it { is_expected.to fail_a_step(:resolve_root_section) }
    end

    context "when the requested root section has reached its link limit" do
      let(:params) { { category_id: category.id, new_section: destination.title } }

      before do
        Fabricate(:doc_categories_sidebar_link, sidebar_section: destination, href: "/t/other/1")
      end

      it "explains that the section is full" do
        stub_const(DocCategories::Index, :MAX_LINKS_PER_SECTION, 1) do
          expect(result).to fail_a_step(:resolve_root_section)
          expect(result["result.step.resolve_root_section"].error).to eq(
            I18n.t("doc_categories.errors.too_many_links", max: 1),
          )
        end
      end
    end

    context "when the sidebar has no room for the requested root section" do
      let(:params) { { category_id: category.id, new_section: "Guides" } }

      it "explains that the sidebar is full" do
        stub_const(DocCategories::Index, :MAX_SECTIONS, 1) do
          expect(result).to fail_a_step(:resolve_root_section)
          expect(result["result.step.resolve_root_section"].error).to eq(
            I18n.t("doc_categories.errors.too_many_sections", max: 1),
          )
        end
      end
    end

    context "when the source no longer contains the topic" do
      let(:params) do
        { category_id: category.id, from_section_id: destination.id, new_section: "Guides" }
      end

      it "preserves the sidebar when the requested move conflicts" do
        expect(result).to fail_a_step(:place_link)
        expect(index.sidebar_sections.pluck(:id)).to eq([destination.id])
      end
    end

    context "when moving an existing link into a section with nested sections" do
      fab!(:source) { Fabricate(:doc_categories_sidebar_section, index:) }
      fab!(:child) do
        Fabricate(
          :doc_categories_sidebar_section,
          index:,
          parent_section: destination,
          position: 10,
        )
      end
      fab!(:link) do
        Fabricate(
          :doc_categories_sidebar_link,
          sidebar_section: source,
          href: topic.relative_url,
          title: "Install guide",
          auto_indexed: true,
        )
      end
      let(:params) { super().merge(from_section_id: source.id) }

      it "appends the saved link after the subsection and preserves its customized title" do
        expect(result).to run_successfully
        expect(link.reload).to have_attributes(
          sidebar_section: destination,
          position: child.position + 1,
          href: topic.relative_url,
          title: "Install guide",
          auto_indexed: false,
        )
      end
    end

    context "when the topic is already in the requested section" do
      fab!(:link) do
        Fabricate(
          :doc_categories_sidebar_link,
          sidebar_section: destination,
          topic:,
          href: topic.relative_url,
        )
      end

      it "preserves the existing placement without a broadcast" do
        expect(messages).to be_empty
        expect(result).to run_successfully
        expect(destination.sidebar_links).to contain_exactly(link)
      end
    end
  end
end
