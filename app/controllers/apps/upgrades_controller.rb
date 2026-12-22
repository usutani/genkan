class Apps::UpgradesController < ApplicationController
  include AppScoped

  def new
    @fetched = @app.fetch
  end

  def create
    redirect_to app_operation_path(@app, @app.upgrade)
  end
end
