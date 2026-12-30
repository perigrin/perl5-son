---
name: a-dropped-probe-is-not-a-refusal
description: t/wire-verify-ratchet.t fails on "no wire dropped" for probe yyo38, which perl itself cannot compile outside chalk's tree
type: project
---

`t/wire-verify-ratchet.t` run by hand counts one dropped wire: probe yyo38 is `use Chalk::Test::Temp;`,
which perl finds only with chalk's `t/lib` in @INC. The ratchet gate leaves the probes out and passes.
**How to apply:** `#dropped 1` in wire-verify's `--probes` run is this one; any other number is new.
