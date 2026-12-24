class Apps::RestorationsController < ApplicationController
  include AppScoped

  before_action :set_backup

  def new
  end

  def create
    redirect_to app_operation_path(@app, @app.restore(@backup))
  end

  private
    # 一覧にあるものだけを受け付ける
    def set_backup
      @backup = @app.backups.find { it.name == params[:backup] } || raise(ActiveRecord::RecordNotFound)
    end
end
