# frozen_string_literal: true

require 'rails_helper'

describe SavedScenario::Create, type: :service do
  let(:client) { instance_double(Faraday::Connection) }
  let(:user) { create(:user) }

  before do
    allow(ApiScenario::SetBound).to receive(:call).and_return(Dry::Monads::Success([]))
    allow(client).to receive(:put).with(
      '/api/v3/scenarios/1', scenario: { keep_compatible: true }
    )
    allow(client).to receive(:post).with(
      '/api/v3/scenarios/1/version', { :description => "" }
    )
  end

  describe '#call' do
    let(:result) { described_class.call(client, params, user) }

    context 'when given valid params' do
      let(:params) { { scenario_id: 1, area_code: :nl2016, end_year: 2050, title: 'Hey' } }

      it 'returns a Dry::Monads::Result' do
        expect(result).to be_a(Dry::Monads::Result)
      end

      it 'is successful' do
        expect(result).to be_success
      end

      it 'returns a SavedScenario' do
        expect(result.value!).to be_a(SavedScenario)
      end

      it 'sets the scenario_id' do
        expect(result.value!.scenario_id).to eq(1)
      end

      it 'binds the Session' do
        result

        expect(ApiScenario::SetBound).to have_received(:call).with(user, Version.default, [ 1 ], true)
      end

      it 'pushes the privacy to the Session after saving' do
        expect { result }.to have_enqueued_job(SavedScenarioCallbacksJob)
          .with(1, user.id, Version.default.tag, array_including(:set_privacy), saved_scenario_id: kind_of(Integer))
      end
    end

    context 'when given no area_code or end_year' do
      let(:params) { { scenario_id: 1, title: 'Hey' } }

      before do
        allow(client).to receive(:get).with('/api/v3/scenarios/1').and_return(
          instance_double(Faraday::Response, body: { 'id' => 1, 'area_code' => 'nl2019', 'end_year' => 2040 })
        )
      end

      it 'is successful' do
        expect(result).to be_success
      end

      it 'infers the area_code from the API scenario' do
        expect(result.value!.area_code).to eq('nl2019')
      end

      it 'infers the end_year from the API scenario' do
        expect(result.value!.end_year).to eq(2040)
      end
    end

    context 'when given no area_code or end_year and no client' do
      let(:params) { { scenario_id: 1, title: 'Hey' } }
      let(:result) { described_class.call(nil, params, user) }

      it 'is not successful' do
        expect(result).to be_failure
      end

      it 'reports the missing area_code and end_year' do
        expect(result.failure.attribute_names).to include(:area_code, :end_year)
      end

      it 'saves nothing' do
        expect { result }.not_to change(SavedScenario, :count)
      end
    end

    context 'when given area_code and end_year' do
      let(:params) { { scenario_id: 1, area_code: 'nl2016', end_year: 2050, title: 'Hey' } }

      before { allow(client).to receive(:get) }

      it 'does not fetch the API scenario' do
        result

        expect(client).not_to have_received(:get)
      end
    end

    context 'when ETEngine fails to bind the Session' do
      let(:params) { { scenario_id: 1, area_code: :nl2016, end_year: 2050, title: 'Hey' } }

      before { allow(ApiScenario::SetBound).to receive(:call).and_return(Dry::Monads::Failure([ :upstream, [ 'Engine down' ] ])) }

      it 'returns an upstream failure' do
        expect(result.failure).to eq([ :upstream, [ 'Engine down' ] ])
      end

      it 'saves nothing' do
        expect { result }.not_to change(SavedScenario, :count)
      end
    end

    context 'when given no scenario_id' do
      let(:params) { { area_code: :nl2019, end_year: 2050, title: 'Hey' } }

      it 'returns a Dry::Monads::Result' do
        expect(result).to be_a(Dry::Monads::Result)
      end

      it 'is not successful' do
        expect(result).to be_failure
      end
    end

    context 'when the user has private scenarios activated' do
      let(:params) { { scenario_id: 1, area_code: :nl2019, end_year: 2050, title: 'Hey' } }

      before { user.update(private_scenarios: true) }

      it 'returns a Dry::Monads::Result' do
        expect(result).to be_a(Dry::Monads::Result)
      end

      it 'is successful' do
        expect(result).to be_success
      end

      it 'returns a SavedScenario' do
        expect(result.value!).to be_a(SavedScenario)
      end

      it 'sets the scenarios privacy' do
        expect(result.value!.private).to be_truthy
      end
    end

    context 'when private is explicitly set to false in params' do
      let(:params) { { scenario_id: 1, area_code: :nl2019, end_year: 2050, title: 'Hey', private: false } }

      before { user.update(private_scenarios: true) }

      it 'sets the provided private parameter' do
        expect(result.value!.private).to be_falsey
      end

      it 'does not use the users default privacy setting' do
        expect(result.value!.private).not_to eq(user.private_scenarios)
      end
    end

    context 'when private is explicitly set to true in params' do
      let(:params) { { scenario_id: 1, area_code: :nl2019, end_year: 2050, title: 'Hey', private: true } }

      before { user.update(private_scenarios: false) }

      it 'sets the provided private parameter' do
        expect(result.value!.private).to be_truthy
      end

      it 'does not use the users default privacy setting' do
        expect(result.value!.private).not_to eq(user.private_scenarios)
      end
    end
  end
end
