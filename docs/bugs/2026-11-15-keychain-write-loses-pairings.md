# A kill while saving the paired phones could lose every pairing

Status: fixed (5edab192)

Found by reading the code before the repository goes public
(2026-11-15). `PairingKeychain.write` deleted the "phones" Keychain
item and then added it again with the new credentials. A kill between the
two left no item, and at the next launch every paired phone had to scan
the code again.

**Not reproduced**: no test kills the app between two Keychain calls. The
fix follows `ProfilePIN`'s write, which has the same reason.

**Fix.** The write updates the item in place (`SecItemUpdate`) and adds it
only when there is none (`errSecItemNotFound`), so the old credentials stay
until the new ones replace them.
