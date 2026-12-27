# 自作アプリに対して行った操作の記録。
#
# すぐ終わる操作は perform で実行する。追加と更新、genkan 自身の再起動は launch で genkan のプロセスから切り離して実行し、
# 結果はあとからファイルで確かめる（settle）。genkan が再起動されても、最後まで進む。
class Operation < ApplicationRecord
  include Detached

  InProgress = Class.new(StandardError)

  KINDS = {
    "add" => "追加", "upgrade" => "更新", "start" => "起動", "stop" => "停止", "restart" => "再起動",
    "backup" => "バックアップ", "restore" => "復元", "pull" => "開発環境へのコピー", "publish" => "公開", "unpublish" => "公開解除"
  }

  belongs_to :app

  enum :status, %w[ processing completed failed ].index_by(&:itself), default: :processing

  validates :kind, inclusion: { in: KINDS.keys }

  scope :latest_first, -> { order(id: :desc) }

  class << self
    def perform(kind, &)
      begin_operation(kind).tap { it.perform(&) }
    end

    # port は、サービスができるまでの間、ほかの追加に割り当てないように取っておくポート
    def launch(kind, *command, chdir: Rails.root, environment_of: nil, port: nil)
      begin_operation(kind, port: port).tap { it.launch(*command, chdir: chdir, environment_of: environment_of) }
    end

    private
      def begin_operation(kind, port: nil)
        processing.each(&:settle)
        create!(kind: kind, port: port, started_at: Time.current)
      rescue ActiveRecord::RecordNotUnique
        raise InProgress, "ほかの操作を実行中です。終わってからもう一度行ってください"
      end
  end

  def perform
    yield
    complete
  rescue Command::Failed, SystemCallError, SQLite3::Exception => error
    fail_with error.message
  ensure
    # 想定外の例外で終わっても、次の操作をできるようにする
    fail_with "途中で止まりました" if processing?
  end

  def kind_name
    KINDS.fetch(kind)
  end

  private
    def complete
      app.added if kind == "add"
      update! status: :completed, finished_at: Time.current
    end

    def fail_with(message)
      update! status: :failed, message: message, finished_at: Time.current
    end
end
