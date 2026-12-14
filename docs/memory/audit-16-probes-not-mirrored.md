# Audit 16 probes not mirrored: their wires break a rule

- Date: 2026-12-14. Branch audit16-wrongs.
- 81 of the 1,601 probes mirrored into chalk's t/data/audit-probes have
  wires that SoN::Verify rejects. The same wires come from pu's producer.
  None gave a wrong answer: chalk's loader refuses each one.
- Owner's decision: mirror only the clean ones. Fix these by class, then
  mirror each probe once its wire verifies (copy it from the producer's
  probe set, add its BASELINE.tsv row).
- Lesson: wire-verify.t prints only the first 31 violations. To see all of
  them, run SoN::Verify per probe (verify each wire; count every rule).
- Lesson: an existing chalk test holds "an unversioned variable through
  its Coerce into substr" as a violation. Fix such a target in the
  producer (give it a memory version). Do not let the verifier look
  through the Coerce.

## The probes, by rule
- alias-not-private: vunverifiedvk59 yunverifiedyb41 yunverifiedye49 yunverifiedyp18
- control-fork: uunverifiedun23 uunverifiedun25 yunverifiedyo27 yunverifiedyo30
- control-sink: uunverifiedun23 uunverifiedun25 yunverifiedyo27 yunverifiedyo30
- effect-floating: tunverifiedtf85 tunverifiedtrc792 tunverifiedtrc793 tunverifiedtrc794 tunverifiedtrc795 tunverifiedtrc796 uunverifiedub67 uunverifiedub68 uunverifiedub69 uunverifiedub70 uunverifiedub71 uunverifiedub72 uunverifiedud446 uunverifiedud448 uunverifiedud449 uunverifiedud450 uunverifiedui08 uunverifiedun51 uunverifiedun52 uunverifiedun55 uunverifiedun59 uunverifiedun60 yunverifiedyo27 yunverifiedyo30
- read-unversioned:args: kfunverifiedkf286 kfunverifiedkf287 tunverifiedtrj080 tunverifiedtrj081 tunverifiedtrj083 tunverifiedtrj085 tunverifiedtrj090 vunverifiedve46
- read-unversioned:my-aggregate: uunverifiedub68 uunverifiedub69 uunverifiedub71 uunverifiedub72 yunverifiedyo22 yunverifiedyo23 yunverifiedyo33
- read-unversioned:my-in-memory: tunverifiedte0985
- read-unversioned:package-aggregate-literal: yunverifiedyo30
- read-unversioned:package: kfunverifiedkf105 kfunverifiedkf106 kfunverifiedkf115 kfunverifiedkf204 kfunverifiedkf205 kfunverifiedkf285 kfunverifiedkf288 khunverifiedkh050 khunverifiedkh051 khunverifiedkh052 khunverifiedkh053 khunverifiedkh054 khunverifiedkh055 khunverifiedkh056 khunverifiedkh057 khunverifiedkh058 khunverifiedkh059 khunverifiedkh060 khunverifiedkh061 khunverifiedkh062 khunverifiedkh063 khunverifiedkh209 khunverifiedkh210 khunverifiedkh211 khunverifiedkh374 tunverifiedtrf434 uunverifiedud589 uunverifiedud591 uunverifieduk567 uunverifieduk569 vunverifiedvi161
- read-unversioned:through-ref: tunverifiedte0111 tunverifiedte0774 tunverifiedte0808 tunverifiedte1148 yunverifiedyo33
- read-unversioned:variable: tunverifiedtf85 uunverifiedun60
- record: tunverifiedtp05 vunverifiedvd84
- store-into-value: uunverifiedug20
- version-off-chain: uunverifiedub67 uunverifiedub68 uunverifiedub69 uunverifiedub70 uunverifiedub71 uunverifiedub72 uunverifiedug19 uunverifiedug20
- write-unreachable: uunverifiedun23 uunverifiedun25 yunverifiedyo27 yunverifiedyo30
