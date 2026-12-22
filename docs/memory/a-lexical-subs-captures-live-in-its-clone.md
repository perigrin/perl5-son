---
name: a-lexical-subs-captures-live-in-its-clone
description: A module's file-level `my sub` is translated from its PROTOCV, but what it captured lives in the CLONE a method's pad holds -- the file's own pad slot got a fresh SV at scope exit; read file-lexical values through the clone (%LEXSUB_CLONE)
metadata:
  type: project
---
`class C { my %K = ...; my sub look { $K{a} } method m { look() } }` in a
followed module: B::SoN's start-up scan called the clonecv "code" (refused
the whole program), and once let through, %K's CHECK value was "not seen":
the PROTOCV's outer slot is empty, and the file CV's pad slot holds a FRESH
SV (perl's SAVEt_CLEARSV replaces a `my` still referenced at scope exit).
The real one is in the clone (CVf_CLONED) held by the method's `&look` slot.

**Why:** chalk's WireReads.pm (`my sub on_chain` over `my %ORDERED_READ`),
self-host ratchet.

**How to apply:** StartUp's clonecv/introcv is not start-up code when its sub
captures only `&subs` and file lexicals (B::SoN::_module_file_lexicals then
reads them, refusing one it cannot see). _anoncode_cv records
PROTOCV => clone; FromOptree's %FILE_LEXICALS read goes through the clone.
A lexical sub made INSIDE a sub (cloned each call) is not this case.
