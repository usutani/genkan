class Apps::IconsController < ApplicationController
  include AppScoped

  def show
    if path = @app.icon_path
      send_file path, type: "image/png", disposition: "inline" if stale?(last_modified: path.mtime)
    else
      head :not_found
    end
  end
end
