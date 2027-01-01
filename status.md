# slab

> Compiler: Nimony 6.0.0 (commit `a02d1c5c4`, 2026-12-29). Usage and API: [README.md](README.md).

Port of the Rust `slab` crate to Nimony: pre-allocated storage for a uniform
type that hands out integer keys; keys are reused after removal (vacant slots
form a linked list, exactly like the crate).

Ported: `initSlab`, `initSlabWithCapacity`, `insert`, `remove`, `tryRemove`,
`get`, `getOrDefault`, `getMut`, `contains`, `len`/`capacity`/`isEmpty`,
`vacantKey`, `clear`, `drain`, `retain`, `shrinkToFit`, `pairs`/`items`
iterators, and `initSlabFromPairs` (the crate's FromIterator/Builder with
its exact key-allocation order). Tests are the crate's own tests/slab.rs
vectors (capacity, retain, from-iterator incl. issue_100, shrink, drain).

Deviations: `Option` becomes `Opt`; `get2Mut`/`getDisjointMut` are omitted
(no safe multi-`var T` aliases out of one slab); `capacity` is tracked
logically with Rust's doubling since Nimony seqs don't expose capacity;
panic-on-invalid-key becomes asserts; `compact` and `VacantEntry` handles
are not ported; key-value iteration yields copies (mutation via `[]=`/`getMut`).
