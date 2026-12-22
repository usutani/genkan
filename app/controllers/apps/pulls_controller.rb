class Apps::PullsController < ApplicationController
  include AppScoped

  def new
  end

  def create
    redirect_to app_operation_path(@app, @app.pull(backup))
  end

  private
    # 一覧にあるものだけを受け付ける。指定がなければ今のデータ
    def backup
      if params[:backup].present?
        @app.backups.find { it.name == params[:backup] } || raise(ActiveRecord::RecordNotFound)
      end
    end
end
