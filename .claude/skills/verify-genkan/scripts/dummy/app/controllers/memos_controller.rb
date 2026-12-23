class MemosController < ActionController::Base
  VERSION = Rails.root.join("VERSION").read.strip

  def index
    render plain: "#{Rails.root.basename} 版#{VERSION}\n#{Memo.order(:id).pluck(:body).join("\n")}\n"
  end
end
