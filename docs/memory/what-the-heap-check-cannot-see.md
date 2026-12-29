---
name: what-the-heap-check-cannot-see
description: a checking T2 program never reuses a block: address-reuse bugs need a run without CHALK_T2_CHECK_HEAP
type: feedback
---
The check finds a leak, a double free and a use after free by keeping every freed
block apart. A table keyed by an address that comes back, or a value read from a
block reused, passes under it.

**How to apply:** run T2's suite both ways. A test about reuse deletes the variable
in a BEGIN block. Build its strings at run time: constants are never freed.
