Rails.application.routes.draw do
  root "launchers#show"

  resources :apps do
    scope module: :apps do
      resource  :run,         only: %i[ create destroy ]
      resource  :restart,     only: :create
      resource  :upgrade,     only: %i[ new create ]
      resource  :log,         only: :show
      resource  :icon,        only: :show
      resource  :position,    only: :update
      resource  :publication, only: %i[ create destroy ]
      resource  :pull,        only: %i[ new create ]
      resource  :restoration, only: %i[ new create ]
      resources :backups,     only: %i[ index create ]
      resources :operations,  only: %i[ index show ]
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
end
