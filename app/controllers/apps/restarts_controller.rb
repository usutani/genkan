class Apps::RestartsController < ApplicationController
  include AppScoped

  def create
    redirect_after @app.restart
  end
end
