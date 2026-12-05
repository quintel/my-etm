# frozen_string_literal: true

require 'rails_helper'

# Every admin page answers 404 to anyone who is not an admin, as if it did not exist
RSpec.describe 'Access to /admin', type: :request do
  # Every route a MyETM controller serves under /admin, as [verb, path, controller]. The jobs
  # dashboard is a mounted engine behind its own admin constraint, so it is not listed.
  def self.admin_routes
    Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix('(.:format)')
      controller = route.defaults[:controller]

      next unless controller && (path == '/admin' || path.start_with?('/admin/'))

      [ route.verb, path, controller ]
    end
  end

  let(:other_user) { FactoryBot.create(:user) }
  let(:featured_user) { FactoryBot.create(:featured_scenario_user, user: other_user) }
  let(:version) { FactoryBot.create(:version) }

  # Fills each placeholder in the path (:id, :user_id, ...) with a record that exists, so a 404
  # comes from the admin check and not from a missing record. A route with a placeholder not
  # listed here raises a KeyError naming it: add a record for it.
  def admin_path(path, controller)
    ids = {
      [ 'admin/users', 'user_id' ] => other_user.id,
      [ 'admin/featured_scenario_users', 'id' ] => featured_user.id,
      [ 'admin/versions', 'id' ] => version.id
    }

    path.gsub(/:(\w+)/) { ids.fetch([ controller, Regexp.last_match(1) ]).to_s }
  end

  # Without any routes found, the examples below would pass without checking anything
  it 'finds the admin routes' do
    expect(self.class.admin_routes.map(&:last)).to include('admin/users', 'admin/featured_scenario_users')
  end

  # Two examples per route: a guest, and a signed-in user who is not an admin
  admin_routes.each do |verb, path, controller|
    describe "#{verb} #{path}" do
      it 'is not found for guests' do
        public_send(verb.downcase, admin_path(path, controller))

        expect(response).to have_http_status(:not_found)
      end

      it 'is not found for non-admins' do
        sign_in(FactoryBot.create(:user))
        public_send(verb.downcase, admin_path(path, controller))

        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
