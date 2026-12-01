# frozen_string_literal: true

require 'rails_helper'

describe SavedScenarioHistoryController, vcr: true do
  render_views

  let(:user) { create(:user) }
  let(:saved_scenario) { create(:saved_scenario, user: user, scenario_id: 123, scenario_id_history: [111, 122]) }
  let(:client) { Faraday.new(url: 'http://et.engine') }

  before do
    allow(ApiScenario::SetBound).to receive(:call).and_return(Dry::Monads::Success([]))
    allow(ApiScenario::VersionTags::Update).to receive(:call).and_return(
      ServiceResult.success(
        {
          'user_id' => user.id,
          'description' => 'my last version',
          'last_updated_at' => 2.days.ago.to_json
        }
      )
    )
    allow(ApiScenario::VersionTags::FetchAll).to receive(:call).and_return(ServiceResult.success(
      {
        "123" => {
          'user_id' => user.id,
          'description' => 'my last version',
          'last_updated_at' => 2.days.ago.to_json
        },
        "122" => {},
        "111" => { 'description' => 'my first version', 'last_updated_at' => 3.days.ago.to_json }
      }
    ))
    allow(MyEtm::Auth).to receive(:engine_client).and_return(client)
  end

  context 'with a user that owns the scenario' do
    before do
      sign_in user
    end

    describe 'GET index' do
      before do
        get :index, params: {
          saved_scenario_id: saved_scenario.id
        }
      end

      it 'is succesful' do
        expect(response).to be_ok
      end
    end

    describe 'PUT update' do
      before do
        put :update, format: :turbo_stream, params: {
          saved_scenario_id: saved_scenario.id,
          scenario_id: saved_scenario.scenario_id,
          saved_scenario_history: { description: 'my update' }
        }
      end

      it 'is succesful' do
        expect(response).to be_ok
      end
    end

    describe 'PUT restore' do
      before do
        put :restore, format: :turbo_stream, params: {
          saved_scenario_id: saved_scenario.id,
          scenario_id: 111
        }
      end

      it 'is succesful' do
        expect(response).to be_ok
      end

      it 'restores the scenario' do
        saved_scenario.reload
        expect(saved_scenario.scenario_id).to eq(111)
      end
    end
  end

  context 'with an admin without a role on the scenario' do
    before do
      sign_in create(:admin)
      get :index, params: { saved_scenario_id: saved_scenario.id }
    end

    it 'offers to edit a version description' do
      expect(response.body).to include('toggle-form#showEdit')
    end

    it 'offers to restore an earlier version' do
      expect(response.body).to include('toggle-form#showRestore')
    end
  end

  context 'with a collaborator on the scenario' do
    before do
      collaborator = create(:user)
      create(:saved_scenario_user, saved_scenario:, user: collaborator,
        role_id: User::Roles.index_of(:scenario_collaborator))
      sign_in collaborator
      get :index, params: { saved_scenario_id: saved_scenario.id }
    end

    it 'offers to edit a version description' do
      expect(response.body).to include('toggle-form#showEdit')
    end

    it 'does not offer to restore an earlier version' do
      expect(response.body).not_to include('toggle-form#showRestore')
    end
  end

  context 'with a user without a role on the scenario' do
    before do
      sign_in create(:user)

      put :restore, format: :turbo_stream, params: {
        saved_scenario_id: saved_scenario.id,
        scenario_id: 111
      }
    end

    it 'refuses to restore' do
      expect(response).to have_http_status(:not_found)
    end

    it 'leaves the scenario unchanged' do
      expect(saved_scenario.reload.scenario_id).to eq(123)
    end

    it 'unbinds nothing' do
      expect(ApiScenario::SetBound).not_to have_received(:call)
    end
  end
end
