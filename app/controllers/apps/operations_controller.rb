class Apps::OperationsController < ApplicationController
  include AppScoped

  def index
    @operations = @app.operations.latest_first.limit(100)
  end

  def show
    @operation = @app.operations.find(params[:id]).tap(&:settle)
  end
end
