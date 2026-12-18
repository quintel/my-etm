# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Back to work', type: :request do
  let!(:version) { Version.default }

  def back_to_work(cookie)
    get back_to_etm_path, headers: { 'Cookie' => "etm_last_visited_page=#{cookie}" }
  end

  it 'sends a user with no open scenario to the ETModel landing page' do
    back_to_work('/')
    expect(response).to redirect_to(version.model_url)
  end

  it 'sends a user back to a trusted page' do
    page = "#{version.model_url}/scenario/overview"
    back_to_work(page)
    expect(response).to redirect_to(page)
  end

  it 'refuses an untrusted host' do
    back_to_work('https://evil.example/x')
    expect(response).to redirect_to(root_path)
  end
end
