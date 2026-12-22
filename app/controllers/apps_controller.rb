class AppsController < ApplicationController
  before_action :set_app, only: %i[ show edit update destroy ]

  # ダッシュボード
  def index
    @apps = App.added.ordered.with_units
  end

  def show
    @operations = @app.operations.latest_first.limit(5).each(&:settle)
  end

  # source がなければ候補の一覧、あれば確認画面
  def new
    if params[:source]
      @source = Source.find(params[:source])
    else
      @sources = Source.all
      @adding = App.where(added_at: nil).index_by(&:source_path)
    end
  end

  def create
    source = Source.find(app_params[:source])

    if source.addable?
      operation = App.add(source, name: app_params[:name].presence || source.name).operations.last
      redirect_to operation.completed? ? root_path : app_operation_path(operation.app, operation)
    else
      redirect_to new_app_path, alert: source.problems.to_sentence
    end
  end

  def edit
  end

  def update
    if @app.update(app_params.slice(:name, :hidden, :seed_on_upgrade))
      redirect_to @app
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # genkan の表示から外すだけで、サービス・フォルダ・データには触れない
  def destroy
    if @app.busy?
      redirect_to @app, alert: "操作の実行中は外せません", status: :see_other
    else
      @app.destroy!
      redirect_to apps_path, notice: "#{@app.name} を一覧から外しました", status: :see_other
    end
  end

  private
    def set_app
      @app = App.find(params[:id])
    end

    def app_params
      params.expect(app: %i[ source name hidden seed_on_upgrade ])
    end
end
