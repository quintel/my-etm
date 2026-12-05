# frozen_string_literal: true

require 'rails_helper'

RSpec.describe '/admin/featured_scenario_users', type: :request do
  let(:admin) { FactoryBot.create(:admin) }
  let(:user) { FactoryBot.create(:user) }
  let(:linked_user) { FactoryBot.create(:user) }
  let(:params) { { featured_scenario_user: { name: 'Featured', user_id: linked_user.id } } }

  describe 'GET /admin/featured_scenario_users' do
    it 'shows the featured users to admins' do
      FactoryBot.create(:featured_scenario_user, user: linked_user)
      sign_in(admin)
      get '/admin/featured_scenario_users'

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'POST /admin/featured_scenario_users' do
    it 'creates no featured user for guests' do
      expect { post('/admin/featured_scenario_users', params:) }
        .not_to change(FeaturedScenarioUser, :count)
    end

    it 'creates no featured user for non-admins' do
      sign_in(user)

      expect { post('/admin/featured_scenario_users', params:) }
        .not_to change(FeaturedScenarioUser, :count)
    end

    it 'creates the featured user for admins' do
      sign_in(admin)

      expect { post('/admin/featured_scenario_users', params:) }
        .to change(FeaturedScenarioUser, :count).by(1)
    end
  end

  describe 'PATCH /admin/featured_scenario_users/:id' do
    let(:featured_user) { FactoryBot.create(:featured_scenario_user, name: 'Original') }

    it 'does not rename the featured user for non-admins' do
      sign_in(user)
      patch "/admin/featured_scenario_users/#{featured_user.id}",
        params: { featured_scenario_user: { name: 'Renamed' } }

      expect(featured_user.reload.name).to eq('Original')
    end
  end
end
