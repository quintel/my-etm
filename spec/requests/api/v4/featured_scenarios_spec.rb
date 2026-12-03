# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V4::FeaturedScenarios", type: :request, api: true do
  let(:path)       { "/api/v4/featured_scenarios" }
  let(:serialiser) { Api::V4::FeaturedScenarioSerialiser }

  def ids
    response.parsed_body["data"].map { |item| item["id"] }
  end

  def count_queries
    count = 0
    callback = ->(*) { count += 1 }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }

    count
  end

  describe "GET /api/v4/featured_scenarios" do
    it_behaves_like "an anonymous collection endpoint"

    context "with a featured scenario" do
      let!(:featured_scenario) { create(:featured_scenario, with_owner: true) }

      before { get(path, as: :json) }

      it_behaves_like "a v4 collection response"

      it "renders each entry through the serialiser, never the model as_json" do
        expect(response.parsed_body["data"])
          .to eq([ JSON.parse(serialiser.new(featured_scenario).to_json) ])
      end

      it "serialises only what the apps read" do
        expect(response.parsed_body["data"].first.keys).to contain_exactly(
          "id", "saved_scenario_id", "scenario_id", "title_en", "title_nl", "group", "end_year",
          "version", "author"
        )
      end

      it "names the owner as its author" do
        expect(response.parsed_body.dig("data", 0, "author")).to eq("Featured name")
      end
    end

    it "names no author when it has no owner" do
      create(:featured_scenario)

      get(path, as: :json)

      expect(response.parsed_body.dig("data", 0, "author")).to eq("No author")
    end

    it "answers every featured scenario on one page" do
      create_list(:featured_scenario, Api::V4::BaseController::PAGE_LIMIT + 1)

      get(path, as: :json)

      expect(response.parsed_body["data"].size).to eq(Api::V4::BaseController::PAGE_LIMIT + 1)
    end

    it "issues no further query for each additional featured scenario" do
      create_list(:featured_scenario, 2, with_owner: true)
      get(path, as: :json)

      few = count_queries { get(path, as: :json) }
      create_list(:featured_scenario, 5, with_owner: true)
      many = count_queries { get(path, as: :json) }

      expect(many).to eq(few)
    end

    describe "filtered by version" do
      let(:version)             { create(:version) }
      let!(:on_version)         { create(:featured_scenario, saved_scenario: create(:saved_scenario, version:)) }
      let!(:on_another_version) { create(:featured_scenario) }

      it "lists every featured scenario without a filter" do
        get(path, as: :json)

        expect(ids).to contain_exactly(on_version.id, on_another_version.id)
      end

      it "lists only those of the version tagged" do
        get(path, params: { version: version.tag })

        expect(ids).to eq([ on_version.id ])
      end

      it "lists none for an unknown tag" do
        get(path, params: { version: "no-such-version" })

        expect(response).to have_http_status(:ok)
        expect(ids).to be_empty
      end
    end
  end
end
