# frozen_string_literal: true

require "rails_helper"

describe ApiScenario::FetchMetadata, type: :service do
  let(:client) { instance_double(Faraday::Connection) }

  def engine_returns(session)
    allow(client).to receive(:get).with("/api/v3/scenarios/1")
      .and_return(ServicesHelper::StubResponse.new(true, session))
  end

  it "reads the Session's metadata" do
    engine_returns("id" => 1, "metadata" => { "title" => "Mine" })

    expect(described_class.call(client, 1).value!).to eq("title" => "Mine")
  end

  it "reads a Session without metadata as empty" do
    engine_returns("id" => 1)

    expect(described_class.call(client, 1).value!).to eq({})
  end

  it "fails as upstream when ETEngine cannot be reached" do
    allow(client).to receive(:get).and_raise(Faraday::ConnectionFailed, "down")

    expect(described_class.call(client, 1).failure)
      .to eq([ :upstream, [ "Failed to read the session from ETEngine" ] ])
  end
end
