# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V4::Snapshots", type: :request, api: true do
  let(:owner) { create(:user) }
  let(:saved_scenario) { create(:saved_scenario, user: owner, scenario_id: 100) }
  let(:path) { "/api/v4/saved_scenarios/#{saved_scenario.id}/snapshots" }
  let(:engine) { instance_double(Faraday::Connection, put: nil, post: nil) }
  let(:metadata) { { "title" => "Mine", "tags" => { "colour" => "blue" } } }

  before do
    allow(MyEtm::Auth).to receive(:engine_client).and_return(engine)
    allow(ApiScenario::SetBound).to receive(:call).and_return(Dry::Monads::Success([]))
    allow(ApiScenario::Create).to receive(:call).and_return(Dry::Monads::Success("id" => 200))
    allow(ApiScenario::FetchMetadata).to receive(:call).and_return(Dry::Monads::Success(metadata))
  end

  def save_snapshot(user = owner, scopes = :write)
    post(path, headers: v4_bearer(user, scopes), as: :json)
  end

  def give_role(role)
    create(:saved_scenario_user, saved_scenario:, user: create(:user), role_id: User::Roles.index_of(role)).user
  end

  it "makes a clone of the current Session current, and keeps the old one as a Snapshot" do
    save_snapshot

    expect(response).to have_http_status(:created)
    expect(response.parsed_body).to validate_against_the_v4_envelope(:resource)
    expect(saved_scenario.reload).to have_attributes(scenario_id: 200, scenario_id_history: [ 100 ])
  end

  it "carries the current Session's metadata forward to its clone" do
    save_snapshot

    expect(ApiScenario::Create).to have_received(:call).with(engine, { scenario_id: 100, metadata: })
  end

  context "when the current Session has no metadata" do
    let(:metadata) { {} }

    it "saves with empty metadata" do
      save_snapshot

      expect(response).to have_http_status(:created)
      expect(ApiScenario::Create).to have_received(:call).with(engine, { scenario_id: 100, metadata: {} })
    end
  end

  it "relays the next call to the new current Session" do
    save_snapshot

    get "/api/v4/relay/verdict", headers: v4_bearer(owner, :write).merge(
      "X-Original-URI" => "/api/v4/saved_scenarios/#{saved_scenario.id}/inputs", "X-Original-Method" => "PUT"
    )

    expect(response.headers["X-Engine-Path"]).to eq("/api/v3/scenarios/200/inputs")
  end

  it "lets a collaborator save" do
    save_snapshot(give_role(:scenario_collaborator))

    expect(response).to have_http_status(:created)
  end

  it "refuses a viewer" do
    save_snapshot(give_role(:scenario_viewer))

    expect(response).to have_http_status(:forbidden)
  end

  it "refuses a read scoped token" do
    save_snapshot(owner, :read)

    expect(response).to have_http_status(:forbidden)
  end

  it "refuses a discarded scenario" do
    saved_scenario.discard
    save_snapshot

    expect(response).to have_http_status(:conflict)
  end

  it "answers 502 and changes nothing when the clone fails" do
    allow(ApiScenario::Create).to receive(:call)
      .and_return(Dry::Monads::Failure([ :upstream, [ "Failed to create the session in ETEngine" ] ]))

    save_snapshot

    expect(response.parsed_body.dig("errors", 0, "code")).to eq("upstream_error")
    expect(saved_scenario.reload).to have_attributes(scenario_id: 100, scenario_id_history: [])
  end

  it "answers 502 and changes nothing when the metadata cannot be read" do
    allow(ApiScenario::FetchMetadata).to receive(:call)
      .and_return(Dry::Monads::Failure([ :upstream, [ "Failed to read the session from ETEngine" ] ]))

    save_snapshot

    expect(response.parsed_body.dig("errors", 0, "code")).to eq("upstream_error")
    expect(ApiScenario::Create).not_to have_received(:call)
    expect(saved_scenario.reload).to have_attributes(scenario_id: 100, scenario_id_history: [])
  end

  describe "GET /api/v4/saved_scenarios/:id/snapshots" do
    let(:saved_scenario) do
      create(:saved_scenario, user: owner, private: true, scenario_id: 103, scenario_id_history: [ 101, 102 ])
    end

    def list_snapshots(user = owner, scopes = :read)
      get(path, headers: user ? v4_bearer(user, scopes) : {}, as: :json)
    end

    it "lists the Snapshots oldest first, without the current Session" do
      list_snapshots

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to validate_against_the_v4_envelope(:collection)
      expect(response.parsed_body["data"]).to eq([ { "scenario_id" => 101 }, { "scenario_id" => 102 } ])
    end

    it "lists an empty history as an empty list" do
      saved_scenario.update!(scenario_id_history: [])
      list_snapshots

      expect(response.parsed_body["data"]).to eq([])
    end

    %i[scenario_collaborator scenario_viewer].each do |role|
      it "lets a #{role.to_s.delete_prefix('scenario_')} list" do
        user = create(:user)
        create(:saved_scenario_user, saved_scenario:, user:, role_id: User::Roles.index_of(role))

        list_snapshots(user)

        expect(response.parsed_body["data"].size).to eq(2)
      end
    end

    context "when the scenario is public" do
      before { saved_scenario.update!(private: false) }

      it "lets a signed-out caller list" do
        list_snapshots(nil)

        expect(response.parsed_body["data"].size).to eq(2)
      end

      it "lets a signed-in caller without a role list" do
        list_snapshots(create(:user))

        expect(response.parsed_body["data"].size).to eq(2)
      end
    end

    context "when the scenario is private" do
      let(:read_path) { "/api/v4/saved_scenarios/#{saved_scenario.id}" }

      it "refuses a signed-out caller as reading the scenario does" do
        get(read_path, as: :json)
        read = response.parsed_body

        list_snapshots(nil)

        expect(response).to have_http_status(:unauthorized)
        expect(response.parsed_body).to eq(read)
      end

      it "refuses a signed-in caller without a role as reading the scenario does" do
        stranger = create(:user)
        get(read_path, headers: v4_bearer(stranger, :read), as: :json)
        read = response.parsed_body

        list_snapshots(stranger)

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body).to eq(read)
      end
    end

    it "refuses a discarded scenario" do
      saved_scenario.discard
      list_snapshots

      expect(response).to have_http_status(:conflict)
    end
  end
end
