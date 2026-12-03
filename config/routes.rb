Rails.application.routes.draw do
  # Must be drawn before use_doorkeeper_openid_connect so it wins the route for this path. Serves
  # the same JWKS as Doorkeeper's own controller plus a legacy `kid` entry; see the controller.
  get '/oauth/discovery/keys', to: 'oauth/discovery#keys', as: :oauth_discovery_keys

  use_doorkeeper
  use_doorkeeper_openid_connect

  devise_for :users, path: 'identity', sign_out_via: %i[get post delete], controllers: {
    sessions: 'users/sessions',
    registrations: 'users/registrations',
    passwords: 'users/passwords'
  }

  get '/passthru/last', to: 'passthru#last', as: :back_to_etm

  # Refresh the shared JWT browser session (re-mints the access cookie before it expires).
  post '/session/refresh', to: 'browser_sessions#refresh', as: :refresh_session

  namespace :identity do
    get '/', to: redirect('/identity/profile')
    get 'profile', to: 'settings#index', as: :profile

    get 'change_name', to: 'settings#edit_name', as: :edit_name
    post 'change_name', to: 'settings#update_name'

    get 'change_email', to: 'settings#edit_email', as: :edit_email
    post 'change_email', to: 'settings#update_email'

    get 'change_password', to: 'settings#edit_password', as: :edit_password
    post 'change_password', to: 'settings#update_password'

    post 'change_scenario_privacy', to: 'settings#update_scenario_privacy'

    get 'subscription/:audience', to: 'newsletter#edit', as: :edit_subscription
    patch 'subscription/:audience', to: 'newsletter#update', as: :update_subscription

    resources :tokens, only: [:index, :new, :create, :destroy], as: :tokens
    resources :authorized_applications, only: [:index], as: :authorized_applications
  end

  devise_scope :user do
    get 'identity/delete_account', to: 'users/registrations#confirm_destroy', as: :delete_account
  end

  root :to => "saved_scenarios#index"

  resources :saved_scenarios, except: %i[new create] do
    resource :feature, only: %i[show create update destroy], controller: 'featured_scenarios' do
      get :confirm_destroy
    end

    collection do
      get :list
      post :list
      post :index
      get :open, to: 'open_sessions#show'
    end

    member do
      put :publish
      put :unpublish
      put :discard
      put :undiscard
      get :confirm_destroy
      get :open, to: 'open_scenarios#show'
    end

    resources :users, controller: 'saved_scenario_users' do
      member do
        get :confirm_destroy
      end
    end

    get '/history' => 'saved_scenario_history#index'
    put '/history/:scenario_id' => 'saved_scenario_history#update',  as: :update_history
    put '/history/:scenario_id/restore' => 'saved_scenario_history#restore',  as: :restore_history
  end

  namespace :api do
    legacy_grant_constraints = { version: /[\w.]+/, session_id: /\d+/ }

    # TEMPORARY(legacy-grants-path): deployed engines still call the v2 path. Remove once they call v4
    get "v2/legacy_grants/:version/:session_id",
      to: "v4/legacy_grants#show", constraints: legacy_grant_constraints

    namespace :v4 do
      get "legacy_grants/:version/:session_id",
        to: "legacy_grants#show", constraints: legacy_grant_constraints

      match "relay/verdict", to: "relay#verdict", via: :all
      match "relay/refusal", to: "relay#refusal", via: :all

      resources :featured_scenarios, only: %i[index]
      resources :versions, only: %i[index]
      resources :announcements, only: %i[index]

      resources :collections, only: %i[index show create update destroy] do
        member do
          put :discard
          put :restore
        end
      end

      resources :saved_scenarios, only: %i[index show create update destroy] do
        member do
          put :discard
          put :restore
        end

        resources :snapshots, only: %i[index create]

        resources :users, only: %i[index create], controller: 'saved_scenario_users' do
          collection do
            put :update
            patch :update
            delete :destroy
          end
        end
      end
    end

    namespace :v1 do
      resources :collections, only: %i[index show create update destroy]
      resources :saved_scenarios, only: %i[index show create update destroy] do
        member do
          put :discard
        end

        resources :users, only: %i[index create], controller: 'saved_scenario_users' do
          collection do
            put :update
            delete :destroy
          end
        end
      end
      resources :featured_scenarios, only: %i[index show] do
        collection { get :scenarios }
      end
      resources :versions, only: [:index]
      resources :announcements, only: [:index]
    end
  end

  resources :collections, only: %i[index show new edit destroy update] do
    collection do
      get :list
      post :list
      get :new_transition
      post :create_transition
      post :create_collection, as: :create
      post :index
    end

    member do
      put :discard
      put :undiscard
      get :confirm_destroy
    end
  end

  resources :discarded do
    collection do
      get :index
      post :index
    end
  end

  namespace :admin do
    get '/', to: redirect('/admin/org')
    get 'org',              to: 'users#org'
    get 'user/:user_id',         to: 'users#edit',    as: :edit_user
    put 'user/:user_id',         to: 'users#update',  as: :update_user
    put 'user/:user_id/confirm', to: 'users#confirm', as: :confirm_user

    get 'applications', to: 'staff_applications#index'
    put 'applications', to: 'staff_applications#update'

    resources :users, only: [:index] do
      collection do
        get :list
        post :list
        post :index
      end
    end

    resources :featured_scenario_users

    resource :announcement, only: %i[edit update]

    resources :versions, only: %i[index new create update destroy] do
      get :confirm_destroy, on: :member
    end

    resources :saved_scenarios, only: [:index] do
      collection do
        get :list
        post :list
        post :index
        post :batch_dump
      end
    end

    resources :collections, only: [:index] do
      collection do
        post :list
        get :list
        post :index
      end
    end
  end

  authenticate :user, ->(user) { user.admin? } do
    mount MissionControl::Jobs::Engine, at: '/admin/jobs'
  end

  get :contact, to: 'static_pages#contact'
  post :send_message, to: 'static_pages#send_message'
  get :privacy, to: 'static_pages#privacy'
  get :terms,   to: 'static_pages#terms'
  get :collaborate,   to: 'static_pages#collaborate'
  # get :root,    to: 'static_pages#empty'

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/*
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest

  # Defines the root path route ("/")
  # root "posts#index"
end
