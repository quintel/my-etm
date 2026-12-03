# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V4::SavedScenarios", type: :request, api: true do
  before { allow(ApiScenario::SetBound).to receive(:call).and_return(Dry::Monads::Success([])) }

  let(:class_sym)   { :saved_scenario }
  let(:owner_assoc) { :saved_scenarios }
  let(:owner)      { create(:user) }
  let(:serialiser) { Api::V4::SavedScenarioSerialiser }

  def count_queries
    count = 0
    callback = ->(*) { count += 1 }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }

    count
  end

  describe "GET /api/v4/saved_scenarios" do
    let(:path) { "/api/v4/saved_scenarios" }

    it_behaves_like "a caller-scoped collection endpoint"
    it_behaves_like "a collection of serialisable resources"
    it_behaves_like "a paginated collection endpoint"

    it "lists the caller's own scenarios" do
      own = create(:saved_scenario, user: owner, private: true)

      get(path, headers: v4_bearer(owner, :read), as: :json)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to validate_against_the_v4_envelope(:collection)
      expect(response.parsed_body["data"].map { |item| item["id"] }).to eq([ own.id ])
    end

    it "includes scenarios shared with the caller" do
      viewer   = create(:user)
      scenario = create(:saved_scenario, private: true)
      create(
        :saved_scenario_user,
        saved_scenario: scenario, user: viewer, role_id: User::Roles.index_of(:scenario_viewer)
      )

      get(path, headers: v4_bearer(viewer, :read), as: :json)

      expect(response.parsed_body["data"].map { |item| item["id"] }).to include(scenario.id)
    end

    it "does not enumerate public scenarios the caller has no role on" do
      public_scenario = create(:saved_scenario, private: false)

      get(path, headers: v4_bearer(create(:user), :read), as: :json)

      expect(response.parsed_body["data"].map { |item| item["id"] }).not_to include(public_scenario.id)
    end

    it "excludes scenarios the caller cannot access" do
      inaccessible = create(:saved_scenario, private: true)

      get(path, headers: v4_bearer(create(:user), :read), as: :json)

      expect(response.parsed_body["data"].map { |item| item["id"] }).not_to include(inaccessible.id)
    end

    it "lists only the caller's own scenarios, even for an admin" do
      admin = create(:user, admin: true)
      own   = create(:saved_scenario, user: admin)
      other = create(:saved_scenario, user: owner)

      get(path, headers: v4_bearer(admin, :read), as: :json)

      ids = response.parsed_body["data"].map { |item| item["id"] }
      expect(ids).to eq([ own.id ])
      expect(ids).not_to include(other.id)
    end

    it "excludes discarded scenarios" do
      kept      = create(:saved_scenario, user: owner)
      discarded = create(:saved_scenario, user: owner)
      discarded.discard

      get(path, headers: v4_bearer(owner, :read), as: :json)

      expect(response.parsed_body["data"].map { |item| item["id"] }).to eq([ kept.id ])
    end

    it "does not enumerate private scenarios for a token without the read scope" do
      private_own = create(:saved_scenario, user: owner, private: true)
      public_own  = create(:saved_scenario, user: owner, private: false)

      get(path, headers: v4_bearer(owner, :public), as: :json)

      expect(response).to have_http_status(:ok)
      ids = response.parsed_body["data"].map { |item| item["id"] }
      expect(ids).to include(public_own.id)
      expect(ids).not_to include(private_own.id)
    end

    it "issues no further query for each additional scenario" do
      create_list(:saved_scenario, 5, user: owner)
      headers = v4_bearer(owner, :read)
      get(path, headers: headers, as: :json)

      few = count_queries { get(path, headers: headers, as: :json) }
      create_list(:saved_scenario, 20, user: owner)
      many = count_queries { get(path, headers: headers, as: :json) }

      expect(many).to eq(few)
    end
  end

  describe "GET /api/v4/saved_scenarios/:id" do
    let(:resource) { create(:saved_scenario, user: owner, private: true) }
    let(:path)     { "/api/v4/saved_scenarios/#{resource.id}" }

    it_behaves_like "a read-protected resource"

    it_behaves_like "a serialisable resource"

    it "renders the single-resource kind for the owner" do
      get(path, headers: v4_bearer(owner, :read), as: :json)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to validate_against_the_v4_envelope(:resource)
      expect(response.parsed_body.dig("data", "id")).to eq(resource.id)
    end

    context "when the scenario is public" do
      let(:resource) { create(:saved_scenario, user: owner, private: false) }

      it "is readable by a signed-out caller" do
        get(path, as: :json)

        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe "POST /api/v4/saved_scenarios" do
    let(:path) { "/api/v4/saved_scenarios" }
    let(:strict_attribute)   { :end_year }
    let(:required_attribute) { :title }
    let(:attributes) do
      {
        scenario_id: 123_456,
        title: "My scenario",
        area_code: "nl2023",
        end_year: 2050,
        version: Version.default.tag
      }
    end
    let(:resource_attributes) { attributes }

    it_behaves_like "a serialisable resource on create"
    it_behaves_like "a persistant resource on create"
    it_behaves_like "an action that requires the wrapper key" do
      let(:verb) { :post }
    end

    it "refuses a scenario ETEngine will not bind" do
      allow(ApiScenario::SetBound).to receive(:call).and_return(Dry::Monads::Failure([ :refused, [ 123_456 ] ]))
      post(path, headers: v4_bearer(owner, :write), params: { saved_scenario: attributes }, as: :json)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "points the refusal at the scenario ID" do
      allow(ApiScenario::SetBound).to receive(:call).and_return(Dry::Monads::Failure([ :refused, [ 123_456 ] ]))
      post(path, headers: v4_bearer(owner, :write), params: { saved_scenario: attributes }, as: :json)

      expect(response.parsed_body.dig("errors", 0, "source", "pointer")).to eq("/saved_scenario/scenario_id")
    end

    it "keeps no saved scenario when ETEngine will not bind" do
      allow(ApiScenario::SetBound).to receive(:call).and_return(Dry::Monads::Failure([ :refused, [ 123_456 ] ]))

      expect { post(path, headers: v4_bearer(owner, :write), params: { saved_scenario: attributes }, as: :json) }
        .not_to change(SavedScenario, :count)
    end

    it "creates the scenario and renders the single-resource kind" do
      post(path, headers: v4_bearer(owner, :write), params: { saved_scenario: attributes }, as: :json)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to validate_against_the_v4_envelope(:resource)
      expect(response.parsed_body.dig("data", "title")).to eq("My scenario")

      created = SavedScenario.find(response.parsed_body.dig("data", "id"))
      expect(created.users).to eq([ owner ])
    end

    it "honours a requested version other than the default" do
      other = Version.where.not(id: Version.default.id).first

      post(
        path,
        headers: v4_bearer(owner, :write),
        params: { saved_scenario: attributes.merge(version: other.tag) },
        as: :json
      )

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("data", "version")).to eq(other.tag)
      expect(SavedScenario.find(response.parsed_body.dig("data", "id")).version).to eq(other)
    end

    it "honours a requested privacy over the caller's default" do
      owner.update!(private_scenarios: false)

      post(
        path,
        headers: v4_bearer(owner, :write),
        params: { saved_scenario: attributes.merge(private: true) },
        as: :json
      )

      expect(response.parsed_body.dig("data", "private")).to be(true)
    end

    it "leaves no Scenario behind when ETEngine fails to bind the Session" do
      allow(ApiScenario::SetBound).to receive(:call)
        .and_return(Dry::Monads::Failure([ :upstream, [ "Engine down" ] ]))

      post(path, headers: v4_bearer(owner, :write), params: { saved_scenario: attributes }, as: :json)

      expect(response).to have_http_status(:bad_gateway)
      expect(SavedScenario.where(scenario_id: 123_456)).to be_empty
    end

    describe "when MyETM creates the Session" do
      let(:session) { { "id" => 789, "area_code" => "nl2023", "end_year" => 2050 } }
      let(:engine) { instance_double(Faraday::Connection) }
      let(:other_version) { Version.where.not(id: Version.default.id).first }
      let(:source) { create(:saved_scenario, user: owner, private: true, scenario_id: 456, area_code: "nl2023") }

      before do
        allow(MyEtm::Auth).to receive(:engine_client).and_return(engine)
        allow(ApiScenario::Create).to receive(:call).and_return(Dry::Monads::Success(session))
        allow(ApiScenario::Interpolate).to receive(:call).and_return(Dry::Monads::Success(session))
      end

      def create_scenario(caller = owner, **attributes)
        attributes = { version: (attributes[:source] ? source.version : Version.default).tag }.merge(attributes)
        post(path, headers: v4_bearer(caller, :write), params: { saved_scenario: attributes }, as: :json)
      end

      def viewer_of(scenario)
        create(:saved_scenario_user, saved_scenario: scenario, user: create(:user),
          role_id: User::Roles.index_of(:scenario_viewer)).user
      end

      def created
        SavedScenario.find(response.parsed_body.dig("data", "id"))
      end

      it "creates a fresh Session on latest from an area and end year" do
        create_scenario(title: "Fresh", area_code: "nl2023", end_year: 2050)

        expect(response).to have_http_status(:created)
        expect(ApiScenario::Create).to have_received(:call)
          .with(engine, { area_code: "nl2023", end_year: 2050, private: false })
        expect(created).to have_attributes(scenario_id: 789, version: Version.default, users: [ owner ])
      end

      it "creates the fresh Session private in ETEngine when that is the caller's default" do
        owner.update!(private_scenarios: true)

        create_scenario(title: "Fresh", area_code: "nl2023", end_year: 2050)

        expect(ApiScenario::Create).to have_received(:call)
          .with(engine, { area_code: "nl2023", end_year: 2050, private: true })
        expect(created.private).to be(true)
      end

      it "creates the fresh Session on another Version when asked" do
        create_scenario(title: "Fresh", area_code: "nl2023", end_year: 2050, version: other_version.tag)

        expect(MyEtm::Auth).to have_received(:engine_client).with(owner, other_version, scenario: nil, scopes: anything)
        expect(created.version).to eq(other_version)
      end

      it "clones a private source the caller can read, with a grant on it" do
        create_scenario(title: "Copy", source: source.id)

        expect(response).to have_http_status(:created)
        expect(MyEtm::Auth).to have_received(:engine_client).with(owner, source.version, scenario: [ source ], scopes: anything)
        expect(ApiScenario::Create).to have_received(:call)
          .with(engine, { scenario_id: 456, private: true })
        expect(created).to have_attributes(scenario_id: 789, private: true, area_code: "nl2023")
      end

      it "makes a copy of a private source public when asked" do
        create_scenario(title: "Copy", source: source.id, private: false)

        expect(ApiScenario::Create).to have_received(:call)
          .with(engine, { scenario_id: 456, private: false })
        expect(created.private).to be(false)
      end

      it "lets a viewer copy a private source, private in ETEngine whatever the viewer's default" do
        create_scenario(viewer_of(source), title: "Copy", source: source.id)

        expect(response).to have_http_status(:created)
        expect(ApiScenario::Create).to have_received(:call)
          .with(engine, { scenario_id: 456, private: true })
      end

      it "clones a public source the caller holds no role on" do
        public_source = create(:saved_scenario, user: create(:user), private: false, scenario_id: 456)

        create_scenario(title: "Copy", source: public_source.id)

        expect(response).to have_http_status(:created)
        expect(created).to have_attributes(private: false, users: [ owner ])
      end

      it "clones a featured source" do
        featured = create(:featured_scenario, saved_scenario: create(:saved_scenario, private: false, scenario_id: 456))

        create_scenario(title: "Copy", source: featured.saved_scenario_id)

        expect(response).to have_http_status(:created)
      end

      it "interpolates the source when the end year differs" do
        create_scenario(title: "Earlier", source: source.id, end_year: 2040)

        expect(ApiScenario::Interpolate).to have_received(:call).with(engine, 456, 2040, start_scenario_id: nil, private: true)
        expect(ApiScenario::Create).not_to have_received(:call)
      end

      describe "with a start" do
        let(:start) { create(:saved_scenario, user: owner, private: true, scenario_id: 321, end_year: 2030, area_code: "nl2023") }

        it "interpolates between the start's current Session and the source, with a grant on both" do
          create_scenario(title: "Between", source: source.id, start: start.id, end_year: 2040)

          expect(response).to have_http_status(:created)
          expect(ApiScenario::Interpolate).to have_received(:call).with(engine, 456, 2040, start_scenario_id: 321, private: true)
          expect(MyEtm::Auth).to have_received(:engine_client)
            .with(owner, source.version, scenario: [ source, start ], scopes: anything)
        end

        it "makes the Scenario private in ETEngine too when the start is, though the source is public" do
          source.update!(private: false)

          create_scenario(title: "Between", source: source.id, start: start.id, end_year: 2040)

          expect(created.private).to be(true)
          expect(ApiScenario::Interpolate).to have_received(:call)
            .with(engine, 456, 2040, start_scenario_id: 321, private: true)
        end

        it "refuses a start on another Version, whose Session IDs the source's engine does not know" do
          start.update!(version: other_version)

          create_scenario(title: "Between", source: source.id, start: start.id, end_year: 2040)

          expect(response.parsed_body["errors"].sole).to include(
            "code" => "validation_failed", "source" => { "pointer" => "/saved_scenario/start" }
          )
          expect(ApiScenario::Interpolate).not_to have_received(:call)
        end

        it "answers 404 for a private start the caller cannot read" do
          hidden = create(:saved_scenario, user: create(:user), private: true, end_year: 2030)

          create_scenario(title: "Between", source: source.id, start: hidden.id, end_year: 2040)

          expect(response).to have_http_status(:not_found)
          expect(ApiScenario::Interpolate).not_to have_received(:call)
        end

        it "refuses a viewer of a private start, as it refuses one of a private source" do
          caller = viewer_of(start)
          create(:saved_scenario_user, saved_scenario: source, user: caller, role_id: User::Roles.index_of(:scenario_collaborator))

          create_scenario(caller, title: "Between", source: source.id, start: start.id, end_year: 2040)

          expect(response).to have_http_status(:forbidden)
          expect(ApiScenario::Interpolate).not_to have_received(:call)
        end

        it "answers 409 for a discarded start, before calling ETEngine" do
          start.discard

          create_scenario(title: "Between", source: source.id, start: start.id, end_year: 2040)

          expect(response).to have_http_status(:conflict)
          expect(ApiScenario::Interpolate).not_to have_received(:call)
        end

        it "refuses a start without a source" do
          create_scenario(title: "Between", start: start.id, area_code: "nl2023", end_year: 2040)

          expect(response.parsed_body["errors"]).to include(a_hash_including(
            "detail" => "cannot be given without a source", "source" => { "pointer" => "/saved_scenario/start" }
          ))
        end

        it "refuses a start when the end year does not differ from the source's" do
          [ {}, { end_year: 2050 } ].each do |end_year|
            create_scenario(title: "Between", source: source.id, start: start.id, **end_year)

            expect(response.parsed_body["errors"].sole).to include(
              "code" => "validation_failed", "source" => { "pointer" => "/saved_scenario/start" }
            )
          end
          expect(ApiScenario::Interpolate).not_to have_received(:call)
        end

        it "returns ETEngine's refusal of the start as a validation error" do
          allow(ApiScenario::Interpolate).to receive(:call)
            .and_return(Dry::Monads::Failure(end_year: [ "must be posterior to the start scenario end year" ]))

          create_scenario(title: "Between", source: source.id, start: start.id, end_year: 2040)

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["errors"].sole).to include("code" => "validation_failed")
        end
      end

      it "refuses a viewer interpolating a private source, which ETEngine allows only for writers" do
        create_scenario(viewer_of(source), title: "Earlier", source: source.id, end_year: 2040)

        expect(response).to have_http_status(:forbidden)
        expect(ApiScenario::Interpolate).not_to have_received(:call)
      end

      it "interpolates a public source the caller holds no role on" do
        public_source = create(:saved_scenario, user: create(:user), private: false, scenario_id: 456)

        create_scenario(title: "Earlier", source: public_source.id, end_year: 2040)

        expect(response).to have_http_status(:created)
      end

      it "answers 409 for a discarded source, before calling ETEngine" do
        source.discard

        create_scenario(title: "Copy", source: source.id)

        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body.dig("errors", 0, "code")).to eq("scenario_discarded")
        expect(ApiScenario::Create).not_to have_received(:call)
      end

      it "answers 404 for a private source the caller cannot read" do
        create_scenario(title: "Copy", source: create(:saved_scenario, user: create(:user), private: true).id)

        expect(response).to have_http_status(:not_found)
        expect(ApiScenario::Create).not_to have_received(:call)
      end

      it "refuses a version that differs from the source's, naming the member" do
        create_scenario(title: "Copy", source: source.id, version: other_version.tag)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"].sole).to include(
          "code" => "validation_failed", "source" => { "pointer" => "/saved_scenario/version" }
        )
      end

      it "refuses a source together with a Session" do
        create_scenario(title: "Copy", source: source.id, scenario_id: 1)

        expect(response.parsed_body["errors"].sole).to include(
          "detail" => "cannot be given with a scenario_id", "source" => { "pointer" => "/saved_scenario/source" }
        )
      end

      it "names the end year when ETEngine refuses the interpolation" do
        allow(ApiScenario::Interpolate).to receive(:call)
          .and_return(Dry::Monads::Failure(end_year: [ "must be prior to the original scenario end year" ]))

        create_scenario(title: "Later", source: source.id, end_year: 2060)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"].sole["source"]).to eq("pointer" => "/saved_scenario/end_year")
      end

      it "answers 502 and leaves no Scenario behind when ETEngine fails" do
        allow(ApiScenario::Create).to receive(:call)
          .and_return(Dry::Monads::Failure([ :upstream, [ "Failed to create the session in ETEngine" ] ]))

        expect { create_scenario(title: "Fresh", area_code: "nl2023", end_year: 2050) }
          .not_to change(SavedScenario, :count)
        expect(response.parsed_body.dig("errors", 0, "code")).to eq("upstream_error")
      end
    end

    it "reports one error per failing attribute, atomically" do
      post(
        path,
        headers: v4_bearer(owner, :write),
        params: { saved_scenario: attributes.except(:title, :area_code) },
        as: :json
      )

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to validate_against_the_v4_envelope(:error)
      expect(response.parsed_body["data"]).to be_nil

      pointers = response.parsed_body["errors"].map { |error| error.dig("source", "pointer") }
      expect(pointers).to include("/saved_scenario/title", "/saved_scenario/area_code")
      expect(response.parsed_body["errors"].map { |error| error["code"] }.uniq).to eq([ "validation_failed" ])
      expect(SavedScenario.where(scenario_id: 123_456)).to be_empty
    end

    it "refuses an unparseable integer rather than storing what it coerces to" do
      post(
        path,
        headers: v4_bearer(owner, :write),
        params: { saved_scenario: attributes.merge(end_year: "random_thing") },
        as: :json
      )

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"].sole).to include(
        "code" => "validation_failed",
        "detail" => "must be an integer",
        "source" => { "pointer" => "/saved_scenario/end_year" }
      )
      expect(SavedScenario.where(scenario_id: 123_456)).to be_empty
    end

    it "refuses an unparseable boolean rather than reading it as true" do
      post(
        path,
        headers: v4_bearer(owner, :write),
        params: { saved_scenario: attributes.merge(private: "banana") },
        as: :json
      )

      expect(response.parsed_body["errors"].sole).to include(
        "detail" => "must be boolean",
        "source" => { "pointer" => "/saved_scenario/private" }
      )
    end

    it "refuses a version tag it cannot resolve, rather than substituting the default" do
      post(
        path,
        headers: v4_bearer(owner, :write),
        params: { saved_scenario: attributes.merge(version: "not-a-version") },
        as: :json
      )

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"].sole).to include(
        "code" => "validation_failed",
        "detail" => "is not a known version",
        "source" => { "pointer" => "/saved_scenario/version" }
      )
      expect(SavedScenario.where(scenario_id: 123_456)).to be_empty
    end

    # Api::CreateCollection::Contract words an absent member the same way.
    it "words an absent member as missing, not as the model's blankness" do
      post(
        path, headers: v4_bearer(owner, :write),
        params: { saved_scenario: attributes.except(:title) }, as: :json
      )

      expect(response.parsed_body["errors"].sole).to include(
        "detail" => "is missing", "source" => { "pointer" => "/saved_scenario/title" }
      )
    end

    it "refuses a member the resource does not have rather than dropping it" do
      post(
        path, headers: v4_bearer(owner, :write),
        params: { saved_scenario: attributes.merge(random_thing: 1) }, as: :json
      )

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body["errors"].sole).to include(
        "code" => "param_invalid", "source" => { "pointer" => "/saved_scenario/random_thing" }
      )
    end

    it "answers 400 param_missing without the saved_scenario key" do
      post(path, headers: v4_bearer(owner, :write), params: {}, as: :json)

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body.dig("errors", 0, "code")).to eq("param_missing")
    end

    it "is refused, not hidden, with only the read scope" do
      post(path, headers: v4_bearer(owner, :read), params: { saved_scenario: attributes }, as: :json)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body.dig("errors", 0, "code")).to eq("forbidden")
    end

    it "is told to authenticate when signed out, rather than refused" do
      post(path, params: { saved_scenario: attributes }, as: :json)

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "PUT /api/v4/saved_scenarios/:id" do
    let(:resource) { create(:saved_scenario, user: owner, private: true) }
    let(:path)     { "/api/v4/saved_scenarios/#{resource.id}" }

    let(:strict_attribute)       { :private }
    let(:strict_attribute_value) { :winnie_the_pooh }
    let(:unupdateable_attribute) { :version }
    let(:resource_attributes)    { { title: "My new scenario" } }
    let(:client)                 { instance_double(Faraday::Connection) }

    before do
      allow(MyEtm::Auth).to receive(:engine_client).and_return(client)
      allow(ApiScenario::UpdatePrivacy).to receive(:call_with_ids).and_return([ ServiceResult.success ])
    end

    it_behaves_like "a write-protected resource" do
      let(:body) { { saved_scenario: resource_attributes } }
    end
    it_behaves_like "a serialisable resource on update"
    it_behaves_like "a persistant resource on update"
    it_behaves_like "an action that requires the wrapper key" do
      let(:verb) { :put }
    end

    it_behaves_like "a serialisable resource that refuses an unupdateable member"

    it_behaves_like "a persistant resource that ignores its read-only members"
    it_behaves_like "a serialisable resource that refuses an invalid member"
    it_behaves_like "a persistant resource that refuses an invalid member"

    it "updates the writable attributes" do
      put(
        path,
        headers: v4_bearer(owner, :write),
        params: { saved_scenario: { title: "Renamed", private: false } },
        as: :json
      )

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to validate_against_the_v4_envelope(:resource)
      expect(resource.reload.title).to eq("Renamed")
      expect(resource.private).to be(false)
    end

    it "makes the engine Sessions public, granted on the scenario" do
      put(path, headers: v4_bearer(owner, :write), params: { saved_scenario: { private: false } }, as: :json)

      expect(MyEtm::Auth).to have_received(:engine_client)
        .with(owner, resource.version, scenario: resource, scopes: anything)
      expect(ApiScenario::UpdatePrivacy).to have_received(:call_with_ids)
        .with(client, resource.all_scenario_ids, private: false)
    end

    it "refuses re-pointing the engine scenario through the general update action" do
      put(
        path,
        headers: v4_bearer(owner, :write),
        params: { saved_scenario: { scenario_id: 999_999 } },
        as: :json
      )

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body["errors"].sole).to include(
        "detail" => "cannot be set by this action",
        "source" => { "pointer" => "/saved_scenario/scenario_id" }
      )
      expect(resource.reload.scenario_id).not_to eq(999_999)
    end

    it "refuses changing the version through the general update action" do
      other_version = Version.where.not(id: resource.version_id).first

      put(
        path,
        headers: v4_bearer(owner, :write),
        params: { saved_scenario: { version: other_version.tag } },
        as: :json
      )

      expect(response).to have_http_status(:bad_request)
      expect(resource.reload.version_id).not_to eq(other_version.id)
    end

    it "refuses discarding through the general update action" do
      put(
        path,
        headers: v4_bearer(owner, :write),
        params: { saved_scenario: { discarded: true } },
        as: :json
      )

      expect(response).to have_http_status(:bad_request)
      expect(resource.reload.discarded_at).to be_nil
    end

    %i[area_code end_year].each do |member|
      it "refuses changing the #{member} the bound Session fixes" do
        value = member == :end_year ? resource.end_year + 10 : "de"

        put(path, headers: v4_bearer(owner, :write), params: { saved_scenario: { member => value } }, as: :json)

        expect(response).to have_http_status(:bad_request)
        expect(response.parsed_body["errors"].sole).to include(
          "detail" => "cannot be set by this action",
          "source" => { "pointer" => "/saved_scenario/#{member}" }
        )
        expect(resource.reload.public_send(member)).not_to eq(value)
      end
    end

    it "reports a validation failure through the error grammar" do
      put(path, headers: v4_bearer(owner, :write), params: { saved_scenario: { title: "" } }, as: :json)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("errors", 0, "source", "pointer")).to eq("/saved_scenario/title")
      expect(resource.reload.title).not_to eq("")
    end

    it "is refused, not hidden, with only the read scope" do
      put(path, headers: v4_bearer(owner, :read), params: { saved_scenario: { title: "x" } }, as: :json)

      expect(response).to have_http_status(:forbidden)
    end

    # Asserted through the service, which owns the engine calls.
    it "reports a failure that is not the caller's to fix as upstream, not as validation" do
      allow(SavedScenario::Update).to receive(:call)
        .and_return(Dry::Monads::Failure([ :upstream, [ "Engine unreachable" ] ]))

      put(path, headers: v4_bearer(owner, :write), params: { saved_scenario: { title: "x" } }, as: :json)

      expect(response).to have_http_status(:bad_gateway)
      expect(response.parsed_body).to validate_against_the_v4_envelope(:error)
      expect(response.parsed_body["errors"].sole).to eq(
        "status" => 502, "code" => "upstream_error", "detail" => "Engine unreachable"
      )
    end

    it "still reports a record's own errors as validation failures" do
      allow(SavedScenario::Update).to receive(:call) do
        resource.errors.add(:title, "is too short")
        Dry::Monads::Failure(resource.errors)
      end

      put(path, headers: v4_bearer(owner, :write), params: { saved_scenario: { title: "x" } }, as: :json)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"].sole).to include(
        "code" => "validation_failed", "source" => { "pointer" => "/saved_scenario/title" }
      )
    end

    it "is hidden to a stranger" do
      put(
        path,
        headers: v4_bearer(create(:user), :write),
        params: { saved_scenario: { title: "x" } },
        as: :json
      )

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "DELETE /api/v4/saved_scenarios/:id" do
    let(:resource) { create(:saved_scenario, user: owner, private: true) }
    let(:path)     { "/api/v4/saved_scenarios/#{resource.id}" }

    it_behaves_like "a delete-protected resource"
    it_behaves_like "a serialisable resource on delete"
    it_behaves_like "a persistant resource on delete"

    it "hard-deletes and answers 204" do
      delete(path, headers: v4_bearer(owner, :delete), as: :json)

      expect(response).to have_http_status(:no_content)
      expect(response.body).to be_empty
      expect(SavedScenario.exists?(resource.id)).to be(false)
    end

    it "is refused, not hidden, with only the write scope" do
      delete(path, headers: v4_bearer(owner, :write), as: :json)

      expect(response).to have_http_status(:forbidden)
      expect(SavedScenario.exists?(resource.id)).to be(true)
    end

    it "is hidden to a stranger" do
      delete(path, headers: v4_bearer(create(:user), :delete), as: :json)

      expect(response).to have_http_status(:not_found)
    end

    it "keeps the scenario when ETEngine fails to unbind its Sessions" do
      allow(ApiScenario::SetBound).to receive(:call).and_return(Dry::Monads::Failure([ :upstream, [ "Engine down" ] ]))
      delete(path, headers: v4_bearer(owner, :delete), as: :json)

      expect(response).to have_http_status(:bad_gateway)
      expect(SavedScenario.exists?(resource.id)).to be(true)
    end
  end

  describe "PUT /api/v4/saved_scenarios/:id/discard" do
    let(:resource) { create(:saved_scenario, user: owner, private: true) }
    let(:path)     { "/api/v4/saved_scenarios/#{resource.id}/discard" }

    it "discards for a caller with the delete scope" do
      put(path, headers: v4_bearer(owner, :delete), as: :json)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to validate_against_the_v4_envelope(:resource)
      expect(resource.reload.discarded_at).not_to be_nil
    end

    it "is refused, not hidden, with only the write scope" do
      put(path, headers: v4_bearer(owner, :write), as: :json)

      expect(response).to have_http_status(:forbidden)
      expect(resource.reload.discarded_at).to be_nil
    end

    it "is hidden to a stranger" do
      put(path, headers: v4_bearer(create(:user), :delete), as: :json)

      expect(response).to have_http_status(:not_found)
    end

    it "is idempotent" do
      resource.discard
      discarded_at = resource.reload.discarded_at

      put(path, headers: v4_bearer(owner, :delete), as: :json)

      expect(response).to have_http_status(:ok)
      expect(resource.reload.discarded_at).to eq(discarded_at)
    end
  end

  describe "PUT /api/v4/saved_scenarios/:id/restore" do
    let(:resource) { create(:saved_scenario, user: owner, private: true) }
    let(:path)     { "/api/v4/saved_scenarios/#{resource.id}/restore" }

    before { resource.discard }

    it "restores for a caller with the delete scope" do
      put(path, headers: v4_bearer(owner, :delete), as: :json)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to validate_against_the_v4_envelope(:resource)
      expect(resource.reload.discarded_at).to be_nil
    end

    it "is refused, not hidden, with only the write scope" do
      put(path, headers: v4_bearer(owner, :write), as: :json)

      expect(response).to have_http_status(:forbidden)
      expect(resource.reload.discarded_at).not_to be_nil
    end
  end
end
