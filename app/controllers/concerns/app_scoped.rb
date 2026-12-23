module AppScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_app
  end

  private
    def set_app
      @app = App.find(params[:app_id])
    end

    # すぐ終わる操作の結果を伝えて戻る。成功したことは画面の状態で分かる。まだ終わっていなければ、進み具合を表示する
    def redirect_after(operation, to: app_path(@app))
      if operation.processing?
        redirect_to app_operation_path(@app, operation), status: :see_other
      elsif operation.failed?
        redirect_to to, alert: "#{operation.kind_name}に失敗しました：#{operation.message}", status: :see_other
      else
        redirect_to to, notice: "#{operation.kind_name}しました", status: :see_other
      end
    end
end
