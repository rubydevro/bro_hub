require "test_helper"

class BroHub::Safe::CipherTest < ActiveSupport::TestCase
  test "round trips text" do
    cipher_text = BroHub::Safe::Cipher.encrypt("User.find(1).ssn")
    assert_not_includes cipher_text, "ssn"
    assert_equal "User.find(1).ssn", BroHub::Safe::Cipher.decrypt(cipher_text)
  end

  test "garbage does not decrypt" do
    assert_equal "[could not decrypt]", BroHub::Safe::Cipher.decrypt("not encrypted")
  end

  test "nil stays nil" do
    assert_nil BroHub::Safe::Cipher.encrypt(nil)
    assert_nil BroHub::Safe::Cipher.decrypt(nil)
  end

  test "commands are encrypted at rest" do
    with_session do |session|
      session.commands.create!(statements: "Customer.last.card_number")
      raw = ActiveRecord::Base.connection.select_value("SELECT statements FROM bro_hub_console_commands")
      assert_not_includes raw, "card_number"
      assert_equal "Customer.last.card_number", session.commands.last.statements
    end
  end

  test "an explicit key is used and must be 32 bytes" do
    with_safe_config(encryption_key: "short") do
      BroHub::Safe::Cipher.reset!
      assert_raises(BroHub::Safe::Error) { BroHub::Safe::Cipher.encrypt("x") }
    end
  ensure
    BroHub::Safe::Cipher.reset!
  end
end
