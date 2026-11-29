# Drawn inside scope "apm", module: "apm", as: "apm" (see config/routes.rb).
root "overview#show"

get "endpoints" => "endpoints#index", as: :endpoints
get "errors" => "errors#index", as: :errors
get "errors/:id" => "errors#show", as: :error, constraints: { id: /\d+/ }
get "queries" => "queries#index", as: :queries
get "findings" => "findings#index", as: :findings
get "deploys" => "deploys#index", as: :deploys
get "status" => "status#show", as: :status
