# Has an encrypted attribute, to check the console shows ciphertext until unlocked. Its table is created by
# test_helper.rb.
class Secretive < ActiveRecord::Base
  encrypts :name
end
