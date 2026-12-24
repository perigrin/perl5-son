# When the audit probes run

**Owner, 2026-12-24:**
- diagnosing something: only the probes that bear on it
  (`tools/audit-probes.pl --jobs 4 NAME ...`)
- all 25,901: once before a push, as a regression check. Not otherwise.

The tool prints only at its end, sorted by name.
