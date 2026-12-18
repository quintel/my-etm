class PassthruController < ApplicationController
  def last
    last_page = cookies[:etm_last_visited_page]

    # ETModel stores "/" when no scenario was open: send the user to the ETModel landing page.
    if last_page.blank? || last_page == '/'
      redirect_to Version.find_by(tag: active_version_tag)&.model_url || root_path, allow_other_host: true
    elsif valid_redirect_url?(last_page)
      redirect_to last_page, allow_other_host: true
    else
      redirect_to root_path
    end
  end

  private

  def valid_redirect_url?(url)
    uri = URI.parse(url)
    uri.host.blank? || trusted_hosts.include?(uri.host)
  rescue URI::InvalidURIError
    false
  end

  def trusted_hosts
    @trusted_hosts ||= Version.all.flat_map do |version|
      [
        URI.parse(version.model_url).host,
        URI.parse(version.engine_url).host,
        URI.parse(version.collections_url).host,
        "myc.energytransitionmodel.com"             # TODO: remove this once we have a proper redirect
      ]
    end.compact.uniq
  end
end
