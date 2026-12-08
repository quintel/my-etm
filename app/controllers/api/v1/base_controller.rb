module Api
  module V1
    class BaseController < ActionController::API
      include ActionController::MimeResponds

      DEPRECATED_ON = Time.utc(2026, 12, 10)
      SUNSET_ON = Time.utc(2027, 3, 1)

      before_action :announce_deprecation
      after_action :track_token_use

      rescue_from ActionController::ParameterMissing do |e|
        render status: 400, json: { errors: ["param is missing or the value is empty: #{e.param}"] }
      end

      rescue_from ActiveRecord::RecordNotFound do |e|
        if e.model
          render_not_found(errors: ["#{e.model.underscore.humanize} not found"])
        else
          render_not_found
        end
      end

      rescue_from ActiveModel::RangeError do
        render_not_found
      end

      rescue_from CanCan::AccessDenied do |e|
        if e.subject.is_a?(SavedScenario) && !e.subject.private?
          render status: :forbidden, json: { errors: [ "Scenario does not belong to you" ] }
        elsif e.subject.is_a?(Collection)
          render status: :forbidden, json: { errors: [ "Collection does not belong to you" ] }
        else
          render_not_found
        end
      end

      private

      # RFC 9745 and RFC 8594 headers, so a client can see v1 is going and where to move
      def announce_deprecation
        response.set_header("Deprecation", "@#{DEPRECATED_ON.to_i}")
        response.set_header("Sunset", SUNSET_ON.httpdate)
        response.set_header("Link", '</api/v4>; rel="successor-version"')
      end

      # Fetch the user based on the decoded token or session.
      def current_user
        return @current_user if defined?(@current_user)

        @current_user =
          if doorkeeper_token&.accessible?
            User.not_deleted.find_by(id: doorkeeper_token.resource_owner_id)
          elsif session_token_claims
            User.not_deleted.find_by(id: session_token_claims["sub"])
          end
      end

      def current_ability
        @current_ability ||=
          if current_user
            TokenAbility.new(doorkeeper_token || session_token_claims, current_user)
          else
            GuestAbility.new
          end
      end

      # Claims of a self-issued identity JWT (the shared session cookie) presented as a bearer token
      # or as the cookie itself, but not stored as a Doorkeeper token. Verified locally against
      # MyETM's signing key, so the cookie authenticates here exactly as it does at ETEngine. nil for
      # Doorkeeper tokens (PATs, OAuth) and unauthenticated requests. TokenAbility reads scopes
      # straight from this claims hash.
      def session_token_claims
        return @session_token_claims if defined?(@session_token_claims)

        # A stored token is judged by its record, which knows whether it was revoked
        return @session_token_claims = nil if doorkeeper_token

        # request.cookies, not the cookies helper: ActionController::API has no cookie jar.
        token = request.authorization.to_s[/\ABearer (.+)\z/, 1] ||
          request.cookies[JwtSessionCookies::SESSION_COOKIE].presence

        @session_token_claims = token && MyEtm::Auth.verify_jwt(token)
      end

      # The granted scopes, from a stored Doorkeeper token or, for the shared session cookie, the
      # verified JWT claims. Used when forwarding the user's scopes to downstream engine calls.
      def current_scopes
        doorkeeper_token&.scopes || Array(session_token_claims&.dig("scopes"))
      end

      # Send a 404 response with an optional JSON body.
      def render_not_found(body = { errors: [ "Not found" ] })
        render json: body, status: :not_found
      end

      # Processes the controller action.
      #
      # Wraps around the default to rescue malformed params (e.g. JSON bodies)
      # which is currently not possible with `rescue_from`.
      #
      # See: https://github.com/rails/rails/issues/38285
      def process_action(*args)
        super
      rescue ActionDispatch::Http::Parameters::ParseError => e
        render status: 400, json: { errors: [ e.message ] }
      end

      def track_token_use
        if response.status == 200 && doorkeeper_token&.accessible? &&
            doorkeeper_token.application_id.nil?
          TrackPersonalAccessTokenUse.perform_later(doorkeeper_token.id, Time.now.utc)
        end
      end

      def require_user
        render_not_found(errors: ['User not identified']) unless current_user
      end

      # TEMPORARY(v1-engine-proxy): a stable engine's nginx names its Version on calls it proxies here,
      # as clients of the old engine endpoints often send none.
      def requested_version(tag)
        Version.find_by(tag: tag.presence || request.headers["X-Etm-Version"]) || Version.default
      end
    end
  end
end
