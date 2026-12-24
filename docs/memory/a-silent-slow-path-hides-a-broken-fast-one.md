# A silent slow path hides a broken fast one

The fork server (SoN::WireBatch) ran only where SON_XS was set; without it each
audit probe loaded B::SoN again (0.35s of 0.55s) and nothing said so. With it
set, chalk's harness asked for the `json` wire, which chalk no longer reads:
every probe was refused. The test for that path skipped where no XS was built,
so neither was seen.

**Owner, 2026-12-24:** "We should invert it to default to the fast way." The
fork server is the default. No built XS, or one older than its C, is an error
naming the command to run; `SON_XS=''` asks for the slow way.

- A fallback says it fell back, or is an error.
- A test of the fast path does not skip where the fast path is missing.
