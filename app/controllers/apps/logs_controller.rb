class Apps::LogsController < ApplicationController
  include AppScoped

  def show
    @log = @app.unit.log
  end
end
