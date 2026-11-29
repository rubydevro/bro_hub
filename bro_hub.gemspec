require_relative "lib/bro_hub/version"

Gem::Specification.new do |spec|
  spec.name        = "bro_hub"
  spec.version     = BroHub::VERSION
  spec.authors     = [ "Ruby Dev SRL" ]
  spec.email       = [ "office@rubydev.ro" ]
  spec.summary     = "One mountable dashboard for Rails: EnvBro (credentials changes), SafeBro (console audit), CacheBro (Redis cache) and DeadBro (APM stats). Built by the DeadBro team."
  spec.description = "BroHub is one Rails engine with four opt-in features: EnvBro (propose and review encrypted credentials " \
                     "changes), SafeBro (audited, guarded production console sessions), CacheBro (browse, inspect and purge the " \
                     "Redis cache) and DeadBro (performance stats from the dead_bro gem). One mount point, one sidebar, one " \
                     "audit log. Built by the DeadBro team."
  spec.homepage    = "https://www.rubydev.ro"
  spec.license     = "MIT"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/rubydevro/bro_hub"
  spec.metadata["bug_tracker_uri"] = "https://github.com/rubydevro/bro_hub/issues"

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["{app,config,db,lib}/**/*", "MIT-LICENSE", "Rakefile", "README.md", "CHANGELOG.md"].select { |path| File.file?(path) }
  end

  spec.required_ruby_version = ">= 3.2"
  spec.add_dependency "rails", ">= 7.1"
  spec.add_dependency "irb", ">= 1.13"
end
