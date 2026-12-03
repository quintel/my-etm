# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V4::Announcements", type: :request, api: true do
  let(:path)       { "/api/v4/announcements" }
  let(:serialiser) { Api::V4::AnnouncementSerialiser }

  def bodies
    response.parsed_body["data"].map { |item| item["body_en"] }
  end

  describe "GET /api/v4/announcements" do
    let(:version) { create(:version) }

    let!(:on_default) do
      Announcement.create!(version: Version.default, active: true, body_en: "Default", body_nl: "Standaard")
    end

    let!(:on_version) do
      Announcement.create!(version:, active: true, body_en: "Stable", body_nl: "Stabiel")
    end

    it_behaves_like "an anonymous collection endpoint"

    context "without a version" do
      before { get(path, as: :json) }

      it_behaves_like "a v4 collection response"

      it "renders each entry through the serialiser, never the model as_json" do
        expect(response.parsed_body["data"]).to eq([ JSON.parse(serialiser.new(on_default).to_json) ])
      end

      it "serialises only the banner text" do
        expect(response.parsed_body["data"].first.keys).to contain_exactly("body_en", "body_nl")
      end
    end

    it "answers the announcement of the version tagged" do
      get(path, params: { version: version.tag })

      expect(bodies).to eq([ "Stable" ])
    end

    it "answers none for an unknown tag" do
      get(path, params: { version: "no-such-version" })

      expect(response).to have_http_status(:ok)
      expect(bodies).to be_empty
    end

    it "leaves out an inactive announcement" do
      on_version.update!(active: false)

      get(path, params: { version: version.tag })

      expect(bodies).to be_empty
    end
  end
end
