# Never send anything from the dummy app, and keep the agent from starting threads.
DeadBro.configure { |config| config.enabled = false } if defined?(DeadBro)
