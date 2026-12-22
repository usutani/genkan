class Apps::BackupsController < ApplicationController
  include AppScoped

  def index
  end

  def create
    redirect_after @app.back_up, to: app_backups_path(@app)
  end
end
