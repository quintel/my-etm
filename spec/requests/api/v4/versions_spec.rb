# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V4::Versions", type: :request, api: true do
  let(:path)       { "/api/v4/versions" }
  let(:serialiser) { Api::V4::VersionSerialiser }

  def tags
    response.parsed_body["data"].map { |item| item["tag"] }
  end

  describe "GET /api/v4/versions" do
    let!(:older)  { create(:version, created_at: 2.days.ago) }
    let!(:newer)  { create(:version, created_at: 1.day.ago) }
    let!(:hidden) { create(:version, hidden: true) }

    it_behaves_like "an anonymous collection endpoint"

    context "without a filter" do
      before { get(path, as: :json) }

      it_behaves_like "a v4 collection response"

      it "renders each entry through the serialiser, never the model as_json" do
        expect(response.parsed_body["data"]).to include(JSON.parse(serialiser.new(older).to_json))
      end

      it "serialises only what the apps read" do
        expect(response.parsed_body["data"].first.keys).to contain_exactly(
          "tag", "label", "released_on", "model_url", "engine_url"
        )
      end

      it "lists the visible versions, leaving out a hidden one" do
        expect(tags).to include(older.tag, newer.tag)
        expect(tags).not_to include(hidden.tag)
      end
    end

    it "lists only the version tagged" do
      get(path, params: { tag: older.tag })

      expect(tags).to eq([ older.tag ])
    end

    it "does not list a hidden version even when tagged" do
      get(path, params: { tag: hidden.tag })

      expect(tags).to be_empty
    end

    it "lists the newest first with sort=desc" do
      get(path, params: { sort: "desc" })

      expect(tags.index(newer.tag)).to be < tags.index(older.tag)
    end
  end
end
