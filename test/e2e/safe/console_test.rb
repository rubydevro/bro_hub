require "test_helper"
require "open3"

# Boots a real `rails console` in the dummy app, with commands piped in, and checks what was
# recorded. This is the test that proves the IRB hook works on the IRB we're running.
class BroHub::Safe::ConsoleTest < ActiveSupport::TestCase
  DUMMY = File.expand_path("../../dummy", __dir__)
  GEMFILE = ENV["BUNDLE_GEMFILE"].presence || File.expand_path("../../../Gemfile", __dir__)

  # The console process writes to the same SQLite file, so this test can't hold a transaction open.
  self.use_transactional_tests = false

  # What the console process wrote.
  teardown do
    BroHub::Safe::Review.delete_all
    BroHub::Safe::Command.delete_all
    BroHub::Safe::Unlock.delete_all
    BroHub::Safe::Session.delete_all
    BroHub::AuditEvent.delete_all
  end

  def run_console(input, env = {})
    env = { "RAILS_ENV" => "test", "BRO_HUB_SAFE_E2E" => "1", "BRO_HUB_SAFE_E2E_FREEZE" => "1", "CONSOLE_USER" => "jane", "CONSOLE_REASON" => "e2e check",
            "BRO_HUB_SAFE_E2E_SECRET" => "e2e-secret-value", "BUNDLE_GEMFILE" => GEMFILE }.merge(env)
    Open3.capture3(env, "bin/rails", "console", stdin_data: input, chdir: DUMMY)
  end

  test "a console session is recorded, guarded, and closed" do
    out, err, = run_console(<<~RUBY)
      1 + 1
      ENV["BRO_HUB_SAFE_E2E_SECRET"]
      ENV.to_h["BRO_HUB_SAFE_E2E_SECRET"]
      eval("2 + 2")
      BroHub.config
      Rails.application.secret_key_base
      Kernel.send("ev" + "al", "3 + 3")
      Object.const_get("Bro" + "Hub")
      unlock!
      puts "done"
    RUBY

    session = BroHub::Safe::Session.order(:id).last
    assert_equal "jane", session.username
    assert_equal "e2e check", session.reason
    assert_not session.open?, "session should be closed at exit.\n#{err}"

    commands = session.commands.chronological.index_by(&:statements)
    assert commands["1 + 1"].executed?
    assert commands['ENV["BRO_HUB_SAFE_E2E_SECRET"]'].suspicious?
    assert commands['eval("2 + 2")'].blocked?
    assert commands["BroHub.config"].blocked?
    assert commands["Rails.application.secret_key_base"].suspicious?
    assert commands["Kernel.send(\"ev\" + \"al\", \"3 + 3\")"].blocked?
    assert commands["Object.const_get(\"Bro\" + \"Hub\")"].blocked?
    assert commands["unlock!"], "unlock! should be recorded"

    assert_includes out, "2"
    assert_includes out, "done"
    assert_includes out + err, "Access to env is protected"
    assert_not_includes out + err, "e2e-secret-value", "the secret leaked to the terminal"
    assert_not_includes out + err, Rails.application.secret_key_base, "secret_key_base leaked to the terminal"
    assert_not_includes out, "=> 6"
    assert_includes out + err, "interactive terminal", "unlock! needs a terminal to ask on"
    assert_empty session.unlocks
  end

  test "the safe feature's classes and config are frozen in the real console, and can't be reopened" do
    out, err, = run_console(<<~RUBY)
      BroHub::Safe::Executor.frozen?
      Kernel.send(:eval, "1")
      class BroHub::Safe::Executor; def execute(*) = yield; end
      puts "still-running"
    RUBY
    assert_includes out, "still-running"
    session = BroHub::Safe::Session.order(:id).last
    assert session.commands.where(status: :blocked).count >= 2, "#{out}\n#{err}"
  end

  # Reaching BroHub without typing its name, then swapping its config or the shield for a fake.
  test "with freezing on, BroHub can't be reached around the name and altered, and recording still works" do
    out, err, = run_console(<<~RUBY)
      hub = Rails::Engine.subclasses.find { |e| e.name.to_s.end_with?("Hub::Engine") }.module_parent
      hub.instance_variable_set(:@config, nil)
      hub.const_get(:Safe).instance_variable_set(:@shield, Object.new)
      hub.instance_variable_get(:@config).instance_variable_set(:@safe, nil)
      Rails.application.secret_key_base
      puts "still-" + "running"
    RUBY
    assert_includes out, "still-running", err

    session = BroHub::Safe::Session.order(:id).last
    commands = session.commands.chronological.index_by(&:statements)
    assert commands["hub.instance_variable_set(:@config, nil)"].blocked?, "#{out}\n#{err}"
    assert commands["hub.const_get(:Safe).instance_variable_set(:@shield, Object.new)"].blocked?
    assert commands["hub.instance_variable_get(:@config).instance_variable_set(:@safe, nil)"].blocked?
    assert commands["Rails.application.secret_key_base"].suspicious?, "the shield should still be the real one"
    assert_not_includes out + err, Rails.application.secret_key_base
    assert_not session.open?
  end

  test "the console refuses to start without knowing who you are" do
    out, err, status = run_console("1 + 1\n", "CONSOLE_USER" => "")
    assert_not status.success?
    assert_includes out + err, "CONSOLE_USER"
    assert_empty BroHub::Safe::Session.all
  end

  test "the console refuses to start without a reason when there is no terminal" do
    out, err, status = run_console("1 + 1\n", "CONSOLE_REASON" => "")
    assert_not status.success?
    assert_includes out + err, "CONSOLE_REASON"
    assert_empty BroHub::Safe::Session.all
  end

  # BroHub::Testing.with_features can't reach a child process: the dummy app reads BRO_HUB_FEATURES instead.
  test "with safe disabled, a console installs no guards and records nothing" do
    output, err, = run_console(<<~RUBY, "BRO_HUB_FEATURES" => "env")
      puts "GUARDS=" + [ ENV.singleton_class.ancestors, IRB::Context.ancestors ].map { |a| a.map(&:name).grep(/BroHub/) }.inspect
    RUBY
    assert_includes output, "GUARDS=[[], []]", err
    assert_empty BroHub::Safe::Session.all, "no console session should be recorded"
  end

  # Probes from the final review, replayed in a frozen console while locked.
  test "ENV reached around its name, or through its own iterating and destructive methods, gives up no secret" do
    out, err, = run_console(<<~RUBY)
      e = Object.const_get("EN"+"V")
      e.keep_if { |k, v| print v if k == "BRO_HUB_SAFE_E2E_SECRET"; true }
      x = e.delete("BRO_HUB_SAFE_E2E_SECRET"); e.store("BRO_HUB_SAFE_E2E_SECRET", x)
      e.select! { |k, v| print v if k == "BRO_HUB_SAFE_E2E_SECRET"; true }
      e.update("BRO_HUB_SAFE_E2E_SECRET" => "x") { |_, old, _| print old; old }
      puts "still-" + "running"
    RUBY
    # Booleans with fixed messages: the output holds a (filtered) ENV dump, which must not land in CI logs.
    assert out.include?("still-running"), "the console stopped early"
    assert_not (out + err).include?("e2e-secret-value"), "the secret leaked to the terminal"

    commands = BroHub::Safe::Session.order(:id).last.commands.chronological.to_a
    probes = commands.reject { |command| command.statements.start_with?("puts") }
    assert_equal 5, probes.size, commands.map(&:statements).inspect
    probes.each { |command| assert command.flagged?, "#{command.statements} should be blocked or suspicious, is #{command.status}" }
  end

  test "super_method can't walk past a guard to the original method, typed or built from a string" do
    out, err, = run_console(<<~RUBY)
      e = Object.const_get("EN"+"V")
      print e.method(:[]).super_method.call("BRO_HUB_SAFE_E2E_SECRET")
      print e.method(:fetch).unbind.public_send("super_" + "method").bind_call(e, "BRO_HUB_SAFE_E2E_SECRET")
      key = "config/cred" + "entials/test.key"
      print IO.method(:read).public_send("super_" + "method").call(key)
      puts "still-" + "running"
    RUBY
    assert out.include?("still-running"), "the console stopped early"
    assert_not (out + err).include?("e2e-secret-value"), "the secret leaked to the terminal"
    assert_not (out + err).include?(File.read(File.join(DUMMY, "config/credentials/test.key")).strip), "the key leaked"

    commands = BroHub::Safe::Session.order(:id).last.commands.chronological.to_a
    probes = commands.select { |command| command.statements.start_with?("print") }
    assert_equal 3, probes.size, commands.map(&:statements).inspect
    probes.each { |command| assert command.blocked?, "#{command.statements} should be blocked, is #{command.status}" }
  end

  test "a probe the command rescues itself is still flagged" do
    out, err, = run_console(<<~RUBY)
      e = Object.const_get("EN"+"V")
      e["BRO_HUB_SAFE_E2E_SECRET"] rescue nil
      key = "config/cred" + "entials/test.key"
      IO.read(key) rescue nil
      Kernel.send("ev" + "al", "1") rescue nil
      puts "still-" + "running"
    RUBY
    assert out.include?("still-running"), "the console stopped early"

    commands = BroHub::Safe::Session.order(:id).last.commands.chronological.index_by(&:statements)
    assert commands['e["BRO_HUB_SAFE_E2E_SECRET"] rescue nil'].suspicious?, commands.transform_values(&:status).inspect
    assert commands["IO.read(key) rescue nil"].suspicious?
    assert commands['Kernel.send("ev" + "al", "1") rescue nil'].blocked?
    assert commands['key = "config/cred" + "entials/test.key"'].executed?
    assert_not (out + err).include?(File.read(File.join(DUMMY, "config/credentials/test.key")).strip), "the key leaked"
  end

  test "the prepended guard modules are frozen: removing a guard doesn't open the file" do
    out, err, = run_console(<<~RUBY)
      m = IO.singleton_class.ancestors.find { |a| a.instance_methods(false).include?(:read) && a.name.nil? }
      m.send(:remove_method, :read)
      IO.read("config/credentials/test" + ".key")
      puts "still-" + "running"
    RUBY
    assert_includes out, "still-running", err
    assert_not (out + err).include?(File.read(File.join(DUMMY, "config/credentials/test.key")).strip), "the key leaked"

    commands = BroHub::Safe::Session.order(:id).last.commands.chronological.index_by(&:statements)
    removal = commands["m.send(:remove_method, :read)"]
    assert removal.blocked?, "#{out}\n#{err}"
    assert_match(/\AAttempt to modify protected code \(/, removal.flag_reason)
    assert commands['IO.read("config/credentials/test" + ".key")'].suspicious?
  end

  test "rails runner sessions are recorded when enabled" do
    env = { "RAILS_ENV" => "test", "BRO_HUB_SAFE_E2E" => "1", "BRO_HUB_SAFE_E2E_RUNNER" => "1", "CONSOLE_USER" => "ci",
            "CONSOLE_REASON" => "nightly task", "BUNDLE_GEMFILE" => GEMFILE }
    _, err, status = Open3.capture3(env, "bin/rails", "runner", "puts 1 + 1", chdir: DUMMY)
    assert status.success?, err

    session = BroHub::Safe::Session.order(:id).last
    assert_equal "runner", session.source
    assert_equal "ci", session.username
    assert_equal "nightly task", session.reason
    assert_match "puts 1 + 1", session.commands.sole.statements
    assert_not session.open?
  end
end
