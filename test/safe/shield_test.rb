require "test_helper"

class BroHub::Safe::ShieldTest < ActiveSupport::TestCase
  test "starts locked" do
    assert BroHub::Safe.shield.locked?
    assert BroHub::Safe.shield.protects?(:credentials)
  end

  test "unlock records the justification and links the commands typed while unlocked" do
    with_session do |session|
      typed "before = 1"
      unlock justification: "Ticket 42: customer asked"
      typed "during = 2"
      BroHub::Safe.shield.lock(silent: true)
      typed "after = 3"

      unlock = session.unlocks.sole
      assert_equal "Ticket 42: customer asked", unlock.justification
      assert_equal "all", unlock.resources
      assert_not_nil unlock.ended_at

      by_text = session.commands.index_by(&:statements)
      assert_nil by_text["before = 1"].unlock
      assert_equal unlock, by_text["during = 2"].unlock
      assert_nil by_text["after = 3"].unlock
    end
  end

  test "unlock can be limited to some resources" do
    with_session do
      unlock :credentials
      assert BroHub::Safe.shield.unlocked?(:credentials)
      assert_not BroHub::Safe.shield.unlocked?(:env)
      assert BroHub::Safe.shield.protects?(:env)
    end
  end

  test "unlock all opens everything" do
    with_session do
      unlock
      BroHub::Safe::Shield::RESOURCES.each { |resource| assert BroHub::Safe.shield.unlocked?(resource) }
    end
  end

  test "unknown resources are rejected" do
    with_session do
      error = assert_raises(ArgumentError) { BroHub::Safe.shield.unlock([ :bogus ]) }
      assert_match "credentials", error.message
      assert BroHub::Safe.shield.locked?
    end
  end

  test "unlocking needs somebody to answer" do
    with_session do
      stubbing($stdin, :tty?, false) do
        assert_raises(BroHub::Safe::NotInteractive) { BroHub::Safe.shield.unlock([ :all ]) }
      end
      assert BroHub::Safe.shield.locked?
      assert_empty BroHub::Safe::Unlock.all
    end
  end

  test "a new unlock closes the previous window" do
    with_session do |session|
      unlock :env, justification: "first"
      unlock :files, justification: "second"
      assert_equal [ "first", "second" ], session.unlocks.order(:id).map(&:justification)
      assert_not_nil session.unlocks.order(:id).first.ended_at
      assert_nil session.unlocks.order(:id).last.ended_at
    end
  end

  test "unlocking notifies" do
    events = []
    subscriber = ActiveSupport::Notifications.subscribe("unlocked.bro_hub_safe") { |*, payload| events << payload }
    with_session { unlock justification: "why" }
    assert_equal "why", events.sole[:unlock].justification
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  test "encrypted attributes read as ciphertext until unlocked" do
    Secretive.create!(name: "hunter2")
    with_session do
      shown = typed("Secretive.first.name")
      assert_not_equal "hunter2", shown
      assert_not_includes shown, "hunter2"

      unlock :encrypted_data
      assert_equal "hunter2", typed("Secretive.first.name")
    end
  end

  test "encrypted attributes can't be written while locked" do
    record = Secretive.create!(name: "hunter2")
    with_session do
      assert_raises(StandardError) { typed "Secretive.first.update!(name: 'changed')" }
    end
    assert_equal "hunter2", record.reload.name
  end

  test "BroHub::Safe.guard! protects custom resources" do
    with_safe_config(protected_resources: BroHub.config.safe.protected_resources + [ :billing ]) do
      with_session do
        assert_nothing_raised { BroHub::Safe.guard!(:billing) } # not in a console command
        BroHub::Safe.executor.run_as_user do
          error = assert_raises(BroHub::Safe::ProtectedResource) { BroHub::Safe.guard!(:billing, "(invoices)") }
          assert_equal :billing, error.resource
          assert_match "invoices", error.message
        end
        unlock :billing
        BroHub::Safe.executor.run_as_user { assert_nothing_raised { BroHub::Safe.guard!(:billing) } }
      end
    end
  end

  test "resources not in protected_resources are never protected" do
    with_safe_config(protected_resources: [ :env ]) do
      assert_not BroHub::Safe.shield.protects?(:credentials)
      assert BroHub::Safe.shield.protects?(:env)
    end
  end
end
