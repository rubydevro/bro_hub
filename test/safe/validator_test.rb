require "test_helper"

class BroHub::Safe::ValidatorTest < ActiveSupport::TestCase
  def validate(code, locked: true)
    BroHub::Safe::Validator.new(BroHub.config.safe).validate(code, locked: locked)
  end

  def assert_forbidden(code, locked: true)
    assert_raises(BroHub::Safe::ForbiddenCommand, "expected #{code.inspect} to be forbidden") { validate(code, locked: locked) }
  end

  test "ordinary commands pass" do
    assert_nothing_raised do
      validate "User.count"
      validate "Secretive.where(id: 1).first&.created_at"
      validate "module Foo; class Bar; def x = 1; end; end"
    end
  end

  test "reopening protected classes is forbidden" do
    assert_forbidden "class ActiveRecord::Base; def x; end; end"
    assert_forbidden "module ActiveRecord; end"
    assert_forbidden "class ApplicationRecord; end"
    assert_forbidden "class BroHub::Safe::Session; end"
  end

  test "referencing BroHub or IRB is always forbidden, even when unlocked" do
    assert_forbidden "BroHub.config.safe", locked: false
    assert_forbidden "::BroHub::Safe::Session.delete_all", locked: false
    assert_forbidden "IRB.CurrentContext"
    assert_forbidden "ObjectSpace.each_object(Class)"
  end

  test "some constants are only forbidden while locked" do
    assert_forbidden "ActiveRecord::Encryption::Cipher"
    assert_forbidden "Open3.capture2('ls')"
    assert_nothing_raised { validate "ActiveRecord::Encryption::Cipher", locked: false }
  end

  test "ActiveRecord itself is fine to use" do
    assert_nothing_raised { validate "ActiveRecord::Base.connection.tables" }
  end

  test "forbidden methods are caught by name, in any form" do
    assert_forbidden "eval('1')"
    assert_forbidden "send(:eval, '1')"
    assert_forbidden "User.instance_eval { 1 }"
    assert_forbidden "User.class_eval { 1 }"
    assert_forbidden "system('ls')"
    assert_forbidden "exec 'ls'"
    assert_forbidden "`ls`"
    assert_forbidden "%x(ls)"
    assert_forbidden "IO.popen('ls')"
  end

  test "code that does not parse is still checked" do
    assert_forbidden "eval(("
    assert_forbidden "class BroHub::Safe::"
  end

  test "suspicious terms are flagged, not blocked" do
    assert_raises(BroHub::Safe::SuspiciousCommand) { validate "Rails.application.credentials.aws" }
    assert_raises(BroHub::Safe::SuspiciousCommand) { validate "ENV['HOME']" }
  end

  test "forbidden wins over suspicious" do
    assert_forbidden "eval(ENV['X'])"
  end

  test "constant paths are read as written" do
    paths = BroHub::Safe::ParsedCommand.new("ActiveRecord::Encryption::Config.new + Foo + ::Bar::Baz").constant_paths
    assert_equal %w[ ActiveRecord::Encryption::Config Foo Bar::Baz ], paths
  end

  test "binding.eval via public_send is blocked at runtime" do
    assert_raises(BroHub::Safe::ForbiddenCommand) { typed(%(binding.public_send("ev" + "al", "1"))) }
  end

  test "load is blocked" do
    assert_raises(BroHub::Safe::ForbiddenCommand) { typed(%(load "/tmp/x.rb")) }
    assert_raises(BroHub::Safe::ForbiddenCommand) { typed(%(Kernel.public_send("lo" + "ad", "/tmp/x.rb"))) }
  end

  test "other things called load are not blocked" do
    assert_equal({ "a" => 1 }, typed(%(YAML.load("a: 1"))))
    assert_equal 1, typed(%(JSON.load("1")))
    assert_nothing_raised { validate %(Marshal.load(Marshal.dump(1))) }
  end

  test "load is caught at runtime, not by name" do
    assert_nothing_raised { validate %(load "/tmp/x.rb") }
    with_session do |session|
      assert_raises(BroHub::Safe::ForbiddenCommand) { typed(%(load "/tmp/x.rb")) }
      assert session.commands.last.blocked?
    end
  end

  test "with_raw_connection is protected while locked" do
    assert_raises(BroHub::Safe::ProtectedResource) do
      typed("ActiveRecord::Base.connection.send(:with_raw_connection) { |c| c }")
    end
    owner = ActiveRecord::ConnectionAdapters::AbstractAdapter.instance_method(:with_raw_connection).owner
    assert_not_equal ActiveRecord::ConnectionAdapters::AbstractAdapter, owner, "with_raw_connection isn't guarded"
  end

  test "reaching into objects is flagged, not blocked" do
    with_session do |session|
      assert_equal 1, typed("x = Object.new; x.instance_variable_set(:@a, 1)")
      assert session.commands.last.suspicious?
    end
    %w[ instance_variable_get define_singleton_method module_parent ].each do |term|
      assert_raises(BroHub::Safe::SuspiciousCommand, term) { validate "Object.new.#{term}" }
    end
  end

  test "raw_connection is protected while locked" do
    assert_raises(BroHub::Safe::ProtectedResource) { typed("ActiveRecord::Base.connection.raw_connection") }
  end

  test "raw_connection is suspicious" do
    assert_raises(BroHub::Safe::SuspiciousCommand) { validate "ActiveRecord::Base.connection.raw_connection" }
  end

  # Guarded skips methods the owner doesn't define itself, so make sure the guard really sits in front of it.
  test "the raw_connection guard is installed on the adapter" do
    owner = ActiveRecord::ConnectionAdapters::AbstractAdapter.instance_method(:raw_connection).owner
    assert_not_equal ActiveRecord::ConnectionAdapters::AbstractAdapter, owner, "raw_connection isn't guarded"
    assert_not_equal ActiveRecord::ConnectionAdapters::AbstractAdapter, ActiveRecord::Base.connection.method(:raw_connection).owner
  end

  test "library code still uses raw_connection during a command" do
    with_session do
      assert_nothing_raised { BroHub::Safe.executor.run_as_user { ActiveRecord::Base.connection.raw_connection } }
      assert_equal 0, typed("Secretive.count")
    end
  end

  test "raw_connection is available once unlocked" do
    with_session do
      unlock :credentials
      assert_not_nil typed("ActiveRecord::Base.connection.raw_connection")
    end
  end
end
