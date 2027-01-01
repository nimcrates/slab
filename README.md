# slab — Slab for Nimony

![CI](https://github.com/NimCrates/slab/actions/workflows/ci.yml/badge.svg)

A **Nimony** port of the Rust [`slab`](https://crates.io/crates/slab) crate. Built for **Nimony 6.0.0**
(commit `a02d1c5c4`, 2026-12-29). See [status.md](status.md) for what is ported and how it differs.

## Installation

```sh
nimble install https://github.com/NimCrates/slab
# or, inside an Atlas workspace
atlas use https://github.com/NimCrates/slab
```

Then add the package to Nimony's search path: `nimony c -p:"$(nimble path slab)" app.nim`
(repeat `-p:` for each dependency).

## Dependencies

None.

## Development

```sh
nimble typecheck   # nimony check
nimble test        # test suite
nimble doctest     # run the examples below
nimble docs        # HTML docs in docs/
```

A port of the Rust `slab` crate: pre-allocated storage for a uniform type
that hands out integer keys on `insert` and recycles them after removal
(vacant slots form a linked free list). The classic use is object arenas and
slot/id tables — you keep the small integer key and fetch the value back
with it, without hashing anything.

## Import

Each example imports what it needs — typically `import std/[syncio, assertions, opt]`
for `echo`/`assert` plus the `Opt` results, and `import slab`. Every ```nim block
in this file is a complete, runnable program; `nimble doctest` compiles
and runs them all.

## API

| Symbol | Kind | Description |
|---|---|---|
| `Slab[T]` | object | Slot storage handing out integer keys |
| `initSlab[T](): Slab[T]` | proc | New, empty slab |
| `initSlabWithCapacity[T](capacity: int): Slab[T]` | proc | New, empty slab with pre-reserved capacity |
| `initSlabFromPairs[T](pairs: openArray[(int, T)]): Slab[T]` | proc | Build from `(key, value)` pairs (holes stay vacant) |
| `insert(s, val): int` | proc | Store a value, returning the key it is stored under |
| `vacantKey(s): int` | proc | The key the next insert will use |
| `contains(s, key): bool` | proc | Is this key occupied? |
| `get(s, key): Opt[T]` | proc | Fetch by key, `none` when absent |
| `getOrDefault(s, key, def): T` | proc | Fetch by key with a fallback |
| `s[key]` / `s[key] = val` | proc | Direct access (asserts the key is valid) |
| `getMut(s, key): var T` | proc | In-place mutable access (asserts validity) |
| `remove(s, key): T` | proc | Remove by key, returning the value (asserts validity) |
| `tryRemove(s, key): Opt[T]` | proc | Remove by key if present, `none` otherwise |
| `len` / `isEmpty` / `capacity` | proc | Occupied-slot count / capacity queries |
| `clear(s)` | proc | Drop everything |
| `drain(s): seq[T]` | proc | Remove all elements, returning the values in key order |
| `retain(s, f: proc(key, val): bool)` | proc | Keep only elements where `f(key, value)` is true |
| `shrinkToFit(s)` | proc | Drop vacant tail entries and repair the free list |
| `pairs` / `items` | iterator | `(key, value)` / value-only iteration, key order |

## Example 1 — insert, fetch, remove, key reuse

```nim
import std/[syncio, assertions, opt]
import slab

var s = initSlab[int]()
assert s.isEmpty
assert s.vacantKey == 0 # the first insert lands on key 0

let key = s.insert(10)
assert s[key] == 10
assert s.get(key).get(0) == 10
assert s.contains(key)
assert not s.isEmpty

# Removing frees the slot, so the same key is handed out again:
assert s.remove(key) == 10
assert not s.contains(key)
assert s.get(key).isNone
let again = s.insert(99)
assert again == key # the slot was recycled
assert s[again] == 99

# initSlabWithCapacity pre-reserves storage; capacity is logical here:
var w = initSlabWithCapacity[int](10)
for i in 0 ..< 10:
  let k = w.insert(i + 10)
  assert w[k] == i + 10
assert w.capacity == 10
echo "basic example OK"
```

## Example 2 — mutation, retain with stable keys

```nim
import std/[syncio, assertions, opt]
import slab

var s = initSlab[int]()
for i in 0 ..< 4:
  discard s.insert(i)

# pairs yields (key, value) for occupied slots in key order:
var total = 0
for (k, v) in s.pairs:
  assert k == v
  total += v
assert total == 6

# In-place mutation: getMut returns a var view, []= replaces the value:
s.getMut(0) = 40
assert s[0] == 40
s[1] = 41
assert s.getOrDefault(1, -1) == 41
assert s.getOrDefault(99, -1) == -1

# tryRemove returns the value as an Opt, or none for a vacant key:
assert s.tryRemove(2).get(-1) == 2
assert s.tryRemove(2).isNone

# retain keeps values passing the predicate; surviving keys stay stable,
# and freed keys are reused by later inserts:
var r = initSlabWithCapacity[int](2)
let key1 = r.insert(0)
let key2 = r.insert(1)
r.retain(proc(k: int; v: int): bool = v mod 2 == 0)
assert r.len == 1
assert r[key1] == 0
assert not r.contains(key2)
assert r.insert(123) == key2 # key2's slot was recycled
assert r.len == 2
echo "mutation example OK"
```

## Example 3 — building from pairs, drain, shrink

```nim
import std/[syncio, assertions, opt]
import slab

# initSlabFromPairs builds a slab from (key, value) pairs; missing keys
# become vacant slots, and iteration follows key order:
var s = initSlabFromPairs[string](@[(1, "one"), (50, "fifty"), (3, "three"),
                                    (20, "twenty")])
assert s.len == 4
assert s.vacantKey == 0 # key 0 is the lowest hole
var acc: seq[string] = @[]
for v in s.items:
  acc.add v
assert acc == @["one", "three", "twenty", "fifty"]

# drain removes every element and returns the values in key order:
var d = initSlab[int]()
for i in 0 ..< 3:
  discard d.insert(i)
let vals = d.drain()
assert vals == @[0, 1, 2]
assert d.isEmpty

# shrinkToFit drops vacant tail entries and repairs the free list:
var t = initSlabWithCapacity[string](8)
discard t.insert("foo")
let bar = t.insert("bar")
discard t.insert("baz")
let quux = t.insert("quux")
discard t.remove(quux)
discard t.remove(bar)
t.shrinkToFit()
assert t.len == 2
assert t.get(0).get("") == "foo"
assert t.get(2).get("") == "baz"
assert t.vacantKey == bar # the surviving hole still hands out `bar`
echo "builders example OK"
```

## Notes

- `Option`-returning methods use `Opt` from `std/opt`; `remove`/`[]`/`[]=`
  assert on invalid keys where Rust panics.
- `capacity` is tracked logically (doubling like Rust's `Vec`), because
  Nimony seqs do not expose their allocation capacity.
- `get2Mut`/`getDisjointMut` and `compact` are not ported; iteration yields
  copies — mutate through `[]=`/`getMut` instead.
- See [status.md](status.md) for the full deviation list.

## Credits and license

Ported from [`slab`](https://crates.io/crates/slab); credit for the design belongs to its authors. The Nim port is by Ghazali.
License: `MIT`. See [LICENSE](LICENSE).
