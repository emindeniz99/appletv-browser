# The TV ignored every press after an install

Status: fixed (9a7e2c4)

Two processes of the app ran at once after installing over a running app;
the stale one sat in front and ignored input. Not a code bug: the install
procedure now stops the running app first (`9a7e2c4`, `docs/testing.md`).
