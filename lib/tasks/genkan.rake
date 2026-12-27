namespace :genkan do
  desc "運用環境の URL を表示する"
  task url: :environment do
    url = LiveUrl.new

    if problem = url.problem
      abort "genkan の URL を表示できません：#{problem}"
    else
      puts url
    end
  end
end
