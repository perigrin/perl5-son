# The POSIX test cases wait for POSIX support

**Ruling (owner, 2026-12-23):** "Delete the posix tests until we have posix
support." Tests for something ruled out for now are deleted, not kept red.

Chalk commit cf4be6188 deletes nine cases, from five files in t/bootstrap/ir/. Put
them back with POSIX (XSLoader) support: `git show cf4be6188`.

- llvm-a-stash-key-read.t: 2 (whether `use POSIX` / `use POSIX ()` made `$main::{floor}`)
- llvm-require-and-inc.t: 3 (%INC after a call and a require; Fcntl.pm in %INC; a require in an arm)
- t2-special-hash-inc.t: 1, t2-the-stash-is-its-class.t: 2, t2-reads-a-v2-wire.t: 1

Two of them passed only because POSIX itself was refused: a "refused by
name" test should match the reason it was written for.

Also ruled that day: no test checks that deleted code is still deleted.

See [The producer owns T1](the-producer-owns-t1.md).
