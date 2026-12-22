class Apps::RunsController < ApplicationController
  include AppScoped

  def create
    redirect_after @app.start
  end

  def destroy
    redirect_after @app.stop
  end
end
