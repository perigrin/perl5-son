---
name: xs-modules-will-be-precompiled-for-chalk
description: The plan for XS modules in programs Chalk compiles - our own pre-compiled versions of the high-river CPAN ones, loaded by XSLoader/DynaLoader
metadata:
  type: project
---

The owner, 2026-12-23: Chalk will end up like PerlOnJava and PetaMem's Perl.
Some high-river CPAN modules are pre-compiled, and DynaLoader or XSLoader is
set up to load our version. Direction, not a task yet: until then T2 refuses a
call of an XSUB by name.

What is there already: the call is in the graph by its name (`Call direct
List::Util::sum`), with no graph of the sub itself.

Related: [[the-producer-owns-t1]]
