namespace :bro_hub do
  namespace :safe do
    desc "Delete console sessions older than config.safe.retention (flagged ones are kept unless keep_flagged is off)"
    task purge: :environment do
      deleted = BroHub::Safe::Session.purge!
      puts "BroHub: purged #{deleted} console session#{'s' unless deleted == 1}"
    end
  end
end
