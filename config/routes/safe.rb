# Drawn inside scope "safe", module: "safe", as: "safe" (see config/routes.rb).
root "sessions#index"

resources :sessions, only: %i[ index show ] do
  resources :reviews, only: :create
end

get "flagged" => "flagged_commands#index", as: :flagged_commands
get "unlocks" => "unlocks#index", as: :unlocks
get "rules" => "rules#show", as: :rules
