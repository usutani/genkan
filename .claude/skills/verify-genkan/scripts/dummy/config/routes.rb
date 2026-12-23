Rails.application.routes.draw do
  root "memos#index"
  get "up" => "rails/health#show"
end
