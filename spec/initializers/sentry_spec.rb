require 'rails_helper'

RSpec.describe 'Sentry' do
  it 'reports exceptions a request leaves unhandled' do
    expect(Rails.application.middleware).to include(Sentry::Rails::CaptureExceptions)
  end

  it 'reports background jobs that fail' do
    expect(ApplicationJob.ancestors).to include(Sentry::Rails::ActiveJobExtensions)
  end

  it 'traces what SENTRY_TRACES asks for' do
    expect(Sentry.configuration.traces_sample_rate).to eq(ENV.fetch('SENTRY_TRACES', 0.1).to_f)
    expect(Sentry.configuration.traces_sampler).to be_nil
  end
end
