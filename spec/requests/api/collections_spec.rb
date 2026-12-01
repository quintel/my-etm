require 'rails_helper'

RSpec.describe "API::Collections", type: :request, api: true do
  let(:user) { create(:user) }

  # A collection is no more readable than the least readable scenario in it. That matches the
  # older scenario-ids URL, where one unreadable scenario failed the whole page.
  describe 'GET /api/v1/collections/:id access' do
    let(:owner) { create(:user) }
    let(:other) { create(:user) }

    def collection_with(*saved_scenarios)
      create(:collection, user: owner, scenarios_count: 0).tap do |coll|
        saved_scenarios.each do |ss|
          create(:collection_saved_scenario, collection: coll, saved_scenario: ss)
        end
      end
    end

    def get_collection(collection, as:)
      headers = as ? access_token_header(as, :read) : {}
      get "/api/v1/collections/#{collection.id}", as: :json, headers: headers
    end

    let(:public_scenario)  { create(:saved_scenario, user: owner, private: false) }
    let(:private_scenario) { create(:saved_scenario, user: owner, private: true) }

    context 'when every scenario is public' do
      let(:second_public_scenario) { create(:saved_scenario, user: owner, private: false) }
      let(:collection) { collection_with(public_scenario, second_public_scenario) }

      it 'is readable by someone who is not the owner' do
        get_collection(collection, as: other)
        expect(response).to have_http_status(:success)
      end

      it 'is readable without a token at all' do
        get_collection(collection, as: nil)
        expect(response).to have_http_status(:success)
      end
    end

    context 'when one scenario of several is not readable' do
      let(:collection) { collection_with(public_scenario, private_scenario) }

      it 'is not readable, even though the other scenario is public' do
        get_collection(collection, as: other)
        expect(response).not_to have_http_status(:success)
      end

      it 'does not return the collection itself' do
        get_collection(collection, as: other)
        expect(response.body).not_to include(collection.title)
      end

      it 'is not readable without a token' do
        get_collection(collection, as: nil)
        expect(response).not_to have_http_status(:success)
      end

      it 'becomes readable once the private scenario is shared with the viewer' do
        create(:saved_scenario_user, saved_scenario: private_scenario, user: other,
          role_id: User::Roles.index_of(:scenario_viewer))

        get_collection(collection, as: other)
        expect(response).to have_http_status(:success)
      end

      it 'is still readable by its owner' do
        get_collection(collection, as: owner)
        expect(response).to have_http_status(:success)
      end
    end

    context 'when the viewer has a role on a private scenario' do
      let(:private_scenario) { create(:saved_scenario, user: owner, private: true, scenario_id: 111) }

      before do
        private_scenario.saved_scenario_users.create!(
          user: other, role_id: User::Roles.index_of(:scenario_viewer)
        )
      end

      it "gives each member the viewer's access level" do
        get_collection(collection_with(public_scenario, private_scenario), as: other)

        expect(JSON.parse(response.body)["scenarios"].pluck("saved_scenario_id", "access"))
          .to contain_exactly([ public_scenario.id, nil ], [ private_scenario.id, "read" ])
      end
    end

    context 'when the collection holds no saved scenarios' do
      let(:bare) { create(:collection, user: owner, scenarios_count: 2) }

      it 'is readable by its owner' do
        get_collection(bare, as: owner)
        expect(response).to have_http_status(:success)
      end

      it 'is not readable by anyone else' do
        get_collection(bare, as: other)
        expect(response).not_to have_http_status(:success)
      end
    end
  end

  describe 'GET /api/v1/collections' do
    context 'with an access token with the correct scope' do
      let!(:user_collection1) { create(:collection, user:) }
      let!(:user_collection2) { create(:collection, user:) }
      let!(:other_collection) { create(:collection) }

      before do
        get '/api/v1/collections',
          as: :json,
          headers: access_token_header(user, :read)
      end

      it 'returns success' do
        expect(response).to have_http_status(:success)
      end

      it 'returns the collections' do
        expect(JSON.parse(response.body)['collections']).to eq([
          user_collection2.as_json,
          user_collection1.as_json
        ])
      end

      it 'does not contain collections from other users' do
        expect(JSON.parse(response.body)['collections']).not_to include(other_collection.as_json)
      end
    end

    context 'with an access token with the correct scope, but the user does not exist' do
      let(:request) do
        get '/api/v1/collections',
          as: :json,
          headers: access_token_header(user, :read)
      end

      before { user.destroy! }

      it 'creates the user from the access token' do
        expect { request }.to change(User, :count).by(1)
      end

      it 'returns success' do
        request
        expect(response).to have_http_status(:success)
      end
    end

    context 'without an access token' do
      before do
        get '/api/v1/collections', as: :json
      end

      it 'returns not found status' do
        expect(response).to have_http_status(:not_found)
      end
    end

    context 'with an access token with the incorrect scope' do
      before do
        get '/api/v1/collections',
          as: :json,
          headers: access_token_header(user, [])
      end

      it 'returns not_found' do
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  # ------------------------------------------------------------------------------------------------

  describe 'GET /api/v1/collections/:id' do
    let(:collection) { create(:collection, user:) }

    context 'with a valid access token' do
      before do
        get "/api/v1/collections/#{collection.id}",
          as: :json,
          headers: access_token_header(user, :read)
      end

      it 'returns success' do
        expect(response).to have_http_status(:success)
      end

      it 'returns the collection' do
        expect(JSON.parse(response.body)).to eq(collection.as_json(access_for: user))
      end
    end

    context 'without an access token' do
      before do
        get "/api/v1/collections/#{collection.id}", as: :json
      end

      it 'returns forbidden' do
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'with an access token with the incorrect scope' do
      before do
        get "/api/v1/collections/#{collection.id}",
          as: :json,
          headers: access_token_header(user, [])
      end

      it 'returns forbidden' do
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when the collection belongs to someone else' do
      let(:different_user) { create(:user) }

      before do
        get "/api/v1/collections/#{collection.id}",
          as: :json,
          headers: access_token_header(different_user, :read)
      end

      it 'returns forbidden' do
        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  # ------------------------------------------------------------------------------------------------

  describe 'POST /api/v1/collections/:id' do
    let(:request) do
      post '/api/v1/collections',
        as: :json,
        params: { collection: collection_attributes },
        headers: headers
    end

    let(:headers) do
      access_token_header(user, :write)
    end

    let(:collection_attributes) do
      {
        area_code: 'nl',
        end_year: 2050,
        scenario_ids: [1, 2, 3],
        title: 'My collection',
        version: Version.default.tag
      }
    end

    context 'when given a valid access token and data, and the user exists' do
      it 'returns created' do
        request
        expect(response).to have_http_status(:created)
      end

      it 'creates a collection' do
        expect { request }.to change(user.collections, :count).by(1)
      end

      it 'returns the collection' do
        request
        expect(JSON.parse(response.body)).to eq(user.collections.last.as_json)
      end

      it 'sets the scenario IDs' do
        request
        expect(JSON.parse(response.body)['scenario_ids']).to eq([1, 2, 3])
      end
    end

    context 'when a stable engine names the Version in a header' do
      let!(:stable) { create(:version, tag: '2027') }
      let(:collection_attributes) { super().except(:version) }
      let(:headers) { access_token_header(user, :write).merge('X-Etm-Version' => '2027') }

      it 'creates the collection on that Version' do
        request
        expect(user.collections.last.version).to eq(stable)
      end
    end

    context 'when given a valid access token and data, but the user does not exist' do
      before { user.destroy! }

      it 'returns created' do
        request
        expect(response).to have_http_status(:created)
      end

      it 'creates the user' do
        expect { request }.to change(User, :count).by(1)
      end

      it 'creates a collection' do
        expect { request }.to change(Collection, :count).by(1)
      end

      it 'returns the collection' do
        request
        expect(JSON.parse(response.body)).to eq(User.last.collections.last.as_json)
      end
    end

    context 'when given a valid access token and invalid data' do
      before { user.destroy! }

      let(:collection_attributes) { super().except(:title) }

      it 'returns unprocessable entity' do
        request
        expect(response).to have_http_status(:unprocessable_content)
      end

      it 'does not create a collection' do
        expect { request }.not_to change(user.collections, :count)
      end
    end

    context 'when given a token without the scenarios:write scope' do
      before { user.destroy! }

      let(:headers) do
        access_token_header(user, 'scenarios:read')
      end

      it 'returns not_found' do
        request
        expect(response).to have_http_status(:not_found)
      end

      it 'does not create a collection' do
        expect { request }.not_to change(user.collections, :count)
      end
    end
  end

  # ------------------------------------------------------------------------------------------------

  describe 'PUT /api/v1/collections/:id (For scenario_ids)' do
    let(:collection) do
      create(
        :collection,
        area_code: 'nl',
        end_year: 2050,
        title: 'My collection',
        user:
      )
    end

    let(:request) do
      put "/api/v1/collections/#{collection.id}",
        as: :json,
        params: { collection: collection_attributes },
        headers: access_token_header(user, :write)
    end

    let(:collection_attributes) do
      {
        area_code: 'uk',
        end_year: 2060,
        title: 'My updated collection',
        scenario_ids: [1000, 2000]
      }
    end

    context 'when given a valid access token and data' do
      it 'returns success' do
        request
        expect(response).to have_http_status(:success)
      end

      it 'updates the collection' do
        keys = collection_attributes.keys - [:scenario_ids]

        expect { request }
          .to change { collection.reload.attributes.symbolize_keys.slice(*keys) }
          .from(area_code: 'nl', end_year: 2050, title: 'My collection')
          .to(collection_attributes.except(:scenario_ids))
      end

      it 'changes the scenario IDs' do
        request
        expect(JSON.parse(response.body)['scenario_ids']).to eq([1000, 2000])
      end
    end

    context 'when updating without scenario IDs' do
      let(:collection_attributes) { super().except(:scenario_ids) }

      it 'returns success' do
        request
        expect(response).to have_http_status(:success)
      end

      it 'does not change the scenario IDs' do
        ids = collection.scenarios.pluck(:scenario_id).sort

        request
        expect(JSON.parse(response.body)['scenario_ids']).to eq(ids)
      end
    end

    context 'when given invalid data' do
      let(:collection_attributes) do
        super().merge(title: '')
      end

      it 'returns unprocessable entity' do
        request
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    context 'when the collection belongs to a different user' do
      let(:request) do
        put "/api/v1/collections/#{collection.id}",
          as: :json,
          params: { collection: collection_attributes },
          headers: access_token_header(create(:user), :write)
      end

      it 'returns forbidden' do
        request
        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  # ------------------------------------------------------------------------------------------------

  describe 'PUT /api/v1/collections/:id (For saved_scenario_ids)' do
    let(:request) do
      put "/api/v1/collections/#{collection.id}",
      as: :json,
      params: { collection: attributes },
      headers: access_token_header(user, :write)
    end

    let(:collection) { create(:collection, interpolation: false, user: user, scenarios_count: 0) }
    let(:ss1) { create(:saved_scenario, user: user) }
    let(:ss2) { create(:saved_scenario, user: user) }
    let(:ss3) { create(:saved_scenario, user: user) }
    let(:attributes) { { title: 'New title' } }

    before do
      collection.saved_scenarios = [ss1, ss2, ss3]
    end

    context 'when updating title' do
      it 'returns a successful response' do
        expect { request }.not_to raise_error
        expect(response).to have_http_status(:ok)
      end

      it 'changes the title' do
        expect { request }.to change { collection.reload.title }
          .to('New title')
      end
    end

    context 'when changing the existing order' do
      let(:attributes) { { saved_scenario_ids: [ss3.id, ss2.id, ss1.id] } }

      it 'returns a successful response' do
        expect { request }.not_to raise_error
        expect(response).to have_http_status(:ok)
      end

      it 'changes the saved_scenario_ids order' do
        expect { request }.to change { collection.reload.saved_scenario_ids }
          .from([ss1.id, ss2.id, ss3.id])
          .to([ss3.id, ss2.id, ss1.id])
      end

      it 'keeps the saved scenarios' do
        before_ids = collection.saved_scenario_ids
        expect { request }.not_to raise_error
        expect(collection.reload.saved_scenario_ids).to match_array(before_ids)
      end
    end

    context 'when inserting a saved scenario in the order' do
      let(:ss4) { create(:saved_scenario, user: user) }
      let(:attributes) { { saved_scenario_ids: [ss1.id, ss4.id, ss2.id, ss3.id] } }

      it 'returns a successful response' do
        expect { request }.not_to raise_error
        expect(response).to have_http_status(:ok)
      end

      it 'changes the saved_scenario_ids order' do
        expect { request }.to change { collection.reload.saved_scenario_ids }
          .from([ss1.id, ss2.id, ss3.id])
          .to([ss1.id, ss4.id, ss2.id, ss3.id])
      end

      it 'adds the new saved scenario' do
        expect { request }.to change { collection.reload.saved_scenario_ids.include?(ss4.id) }
          .from(false).to(true)
      end
    end

    context 'when inserting a saved scenario in the order that is inaccesible by the user' do
      let(:other_user) { create(:user) }
      let(:ss4) { create(:saved_scenario, user: other_user) }
      let(:attributes) { { saved_scenario_ids: [ss1.id, ss4.id, ss2.id, ss3.id] } }

      it 'does not change the saved_scenario_ids order' do
        expect { request }.not_to change { collection.reload.saved_scenario_ids }
      end

      it 'does not add the extra saved scenario' do
        expect { request }.not_to change { collection.reload.saved_scenario_ids.include?(ss4.id) }
      end
    end

    context 'when removing a scenario from the order' do
      let(:attributes) { { saved_scenario_ids: [ss1.id, ss3.id] } }

      it 'changes the saved_scenario_ids order' do
        expect { request }.to change { collection.reload.saved_scenario_ids }
          .from([ss1.id, ss2.id, ss3.id])
          .to([ss1.id, ss3.id])
      end

      it 'removes the saved scenario' do
        expect { request }.to change { collection.reload.saved_scenario_ids.include?(ss2.id) }
          .from(true).to(false)
      end
    end

    context 'when attempting to update an interpolated collection with duplicate end years' do
      let(:collection) { create(:collection, interpolation: true, user: user, scenarios_count: 0) }
      # ss1 and ss2 both end in 2050
      let(:attributes) { { saved_scenario_ids: [ss1.id, ss2.id] } }

      before do
        # A collection which holds its interpolated scenarios directly, rather than as saved
        # scenarios. The validation applies to it just the same.
        collection.saved_scenarios = [ss1]
        collection.scenarios.create!(scenario_id: 1)
        collection.scenarios.create!(scenario_id: 2)
      end

      it 'does not insert a saved_scenario' do
        expect { request }.not_to change { collection.reload.saved_scenario_ids }
        expect(response).to have_http_status(:unprocessable_content)
        expect(JSON.parse(response.body)['scenarios'])
          .to include('must all have a different end year in an interpolated collection')
      end
    end

    context 'when trying to insert too many saved scenarios' do
      let(:many_ss) { Array.new(5) { create(:saved_scenario, user: user) } }
      let(:attributes) { { saved_scenario_ids: [ss1.id, ss2.id, ss3.id, *many_ss.map(&:id)] } }

      it 'does not change the saved_scenario_ids order' do
        expect { request }.not_to change { collection.reload.saved_scenario_ids }
      end
    end

    context 'when removing all saved scenarios' do
      let(:attributes) { { saved_scenario_ids: [] } }

      it 'nothing changes' do
        expect { request }.not_to change { collection.reload.saved_scenario_ids }
      end
    end
  end
  # ------------------------------------------------------------------------------------------------

  describe 'DELETE /api/v1/collections/:id' do
    let!(:collection) { create(:collection, user:) }

    context 'when the collection belongs to the user' do
      let(:request) do
        delete "/api/v1/collections/#{collection.id}",
          as: :json,
          headers: access_token_header(user, :delete)
      end

      it 'returns success' do
        request
        expect(response).to have_http_status(:success)
      end

      it 'removes the collection' do
        expect { request }.to change(user.collections, :count).by(-1)
      end
    end

    context 'when missing the scenarios:delete scope' do
      let(:request) do
        delete "/api/v1/collections/#{collection.id}",
          as: :json,
          headers: access_token_header(user, :write)
      end

      it 'returns forbidden' do
        request
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when the collection belongs to a different user' do
      let(:request) do
        delete "/api/v1/collections/#{collection.id}",
          as: :json,
          headers: access_token_header(create(:user), :delete)
      end

      it 'returns forbidden' do
        request
        expect(response).to have_http_status(:forbidden)
      end
    end
  end
end
