class ApplicationController < ActionController::Base
  rescue_from Command::Failed, Operation::InProgress do |error|
    redirect_back_or_to root_path, alert: error.message, status: :see_other
  end
end
