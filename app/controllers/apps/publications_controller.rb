class Apps::PublicationsController < ApplicationController
  include AppScoped

  def create
    redirect_after @app.publish
  end

  def destroy
    redirect_after @app.unpublish
  end
end
