Sentry.init do |config|
  config.dsn = Settings.sentry_dsn
  config.release = Settings.release

  # Sample rates come from the deployment; the defaults match ETEngine.
  config.traces_sample_rate = ENV.fetch("SENTRY_TRACES", 0.1).to_f
  config.profiles_sample_rate = ENV.fetch("SENTRY_PROFILES", 0.1).to_f
end
