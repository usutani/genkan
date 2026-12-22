class Apps::PositionsController < ApplicationController
  include AppScoped

  def update
    @app.move_to params.expect(:position)
    redirect_to apps_path, status: :see_other
  end
end
