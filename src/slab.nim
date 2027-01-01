## slab — a port of the Rust `slab` crate to Nimony.
##
## Pre-allocated storage for a uniform data type: insertion hands out integer
## keys; keys are reused after removal (vacant slots form a linked list).
## Model: seq of `Entry[T]` (occupied value / vacant next-free-index).
##
## Nim adaptations:
## - `Option`-returning methods use `Opt[T]` from `std/opt`.
## - `capacity` is tracked logically (doubling like Rust's Vec) since Nimony
##   seqs do not expose their capacity.
## - `get2Mut`/`getDisjointMut` omitted (multiple `var T` aliases out of one
##   slab are not expressible safely).
## - `retain` takes a `proc(key: int; val: T): bool` closure.

import std/[assertions, opt]

type
  Entry*[T] = object
    case occupied: bool
    of true:
      val: T
    of false:
      next: int ## next vacant slot when this slot is vacant

  Slab*[T] = object
    entries: seq[Entry[T]]
    len: int  ## number of occupied slots
    next: int ## offset of next free slot; == entries.len when full
    cap: int  ## logical capacity (Nim seq capacity is not observable)

proc initSlab*[T](): Slab[T] =
  ## New, empty slab (Slab::new).
  Slab[T](entries: newSeq[Entry[T]](), len: 0, next: 0, cap: 0)

proc initSlabWithCapacity*[T](capacity: int): Slab[T] =
  ## New, empty slab with the given capacity (Slab::with_capacity).
  result = Slab[T](entries: newSeqOfCap[Entry[T]](capacity), len: 0,
                   next: 0, cap: capacity)

proc len*[T](s: Slab[T]): int = s.len
proc isEmpty*[T](s: Slab[T]): bool = s.len == 0
proc capacity*[T](s: Slab[T]): int = s.cap

proc clear*[T](s: var Slab[T]) =
  s.len = 0
  s.next = 0
  s.entries.setLen(0)

proc insertAt[T](s: var Slab[T]; key: int; val: sink T) =
  inc s.len
  if key == s.entries.len:
    if s.entries.len == s.cap:
      s.cap = if s.cap == 0: 1 else: s.cap * 2
    s.entries.add Entry[T](occupied: true, val: val)
    s.next = key + 1
  else:
    s.next = s.entries[key].next
    s.entries[key] = Entry[T](occupied: true, val: val)

proc insert*[T](s: var Slab[T]; val: sink T): int =
  ## Store a value, returning the key it is stored under.
  result = s.next
  s.insertAt(result, val)

proc vacantKey*[T](s: Slab[T]): int =
  ## Key the next insert will use.
  s.next

proc contains*[T](s: Slab[T]; key: int): bool =
  key < s.entries.len and s.entries[key].occupied

proc tryRemove*[T](s: var Slab[T]; key: int): Opt[T] =
  ## Remove by key if present (Slab::try_remove), returning the value.
  if s.contains(key):
    result = some(s.entries[key].val)
    s.entries[key] = Entry[T](occupied: false, next: s.next)
    dec s.len
    s.next = key
  else:
    result = none[T]()

proc remove*[T](s: var Slab[T]; key: int): T =
  ## Remove and return the value (Rust panics "invalid key"; we assert).
  assert s.contains(key), "invalid key"
  result = s.entries[key].val
  s.entries[key] = Entry[T](occupied: false, next: s.next)
  dec s.len
  s.next = key

proc get*[T](s: Slab[T]; key: int): Opt[T] =
  if s.contains(key):
    result = some(s.entries[key].val)
  else:
    result = none[T]()

proc getOrDefault*[T](s: Slab[T]; key: int; def: T): T =
  if s.contains(key):
    result = s.entries[key].val
  else:
    result = def

proc `[]`*[T](s: Slab[T]; key: int): T =
  assert s.contains(key), "invalid key"
  s.entries[key].val

proc `[]=`*[T](s: var Slab[T]; key: int; val: sink T) =
  assert s.contains(key), "invalid key"
  s.entries[key].val = val

proc getMut*[T](s: var Slab[T]; key: int): var T =
  ## In-place mutable access (Slab::get_mut); asserts the key is valid.
  assert s.contains(key), "invalid key"
  s.entries[key].val

iterator pairs*[T](s: Slab[T]): (int, T) =
  ## Iterate (key, value) for occupied slots, like `slab.iter()`.
  for i in 0 ..< s.entries.len:
    if s.entries[i].occupied:
      yield (i, s.entries[i].val)

iterator items*[T](s: Slab[T]): T =
  for i in 0 ..< s.entries.len:
    if s.entries[i].occupied:
      yield s.entries[i].val

proc drain*[T](s: var Slab[T]): seq[T] =
  ## Remove all elements and return the occupied values in key order.
  result = newSeq[T]()
  for v in s.items:
    result.add v
  s.clear()

proc retain*[T](s: var Slab[T]; f: proc(key: int; val: T): bool) =
  ## Keep only elements where `f(key, value)` is true (keys preserved).
  var i = 0
  while i < s.entries.len:
    if s.entries[i].occupied and not f(i, s.entries[i].val):
      discard s.tryRemove(i)
    inc i

proc recreateVacantList[T](s: var Slab[T]) =
  ## Repair the vacant list after entries were removed from the tail:
  ## lower keys end up at the head (matches the crate's shrink path).
  s.next = s.entries.len
  var remainingVacant = s.entries.len - s.len
  if remainingVacant == 0:
    return
  var i = s.entries.len - 1
  while i >= 0:
    if not s.entries[i].occupied:
      s.entries[i].next = s.next
      s.next = i
      dec remainingVacant
      if remainingVacant == 0:
        break
    dec i

proc shrinkToFit*[T](s: var Slab[T]) =
  ## Drop vacant tail entries, repair the vacant list, shrink capacity.
  let lenBefore = s.entries.len
  while s.entries.len > 0 and not s.entries[s.entries.len - 1].occupied:
    discard s.entries.pop()
  if s.entries.len != lenBefore:
    s.recreateVacantList()
  s.cap = s.entries.len

proc initSlabFromPairs*[T](pairs: openArray[(int, T)]): Slab[T] =
  ## Build a slab from (key, value) pairs (the crate's FromIterator /
  ## `Builder`): duplicate keys overwrite; holes become vacant entries;
  ## a pair landing on an existing hole marks the list broken and it is
  ## recreated ascending (lower keys first).
  result = Slab[T](entries: newSeq[Entry[T]](), len: 0, next: 0, cap: 0)
  var
    vacantListBroken = false
    firstVacantIndex = -1
  for p in pairs:
    let key = p[0]
    if key < result.entries.len:
      if not result.entries[key].occupied:
        vacantListBroken = true
        inc result.len
      result.entries[key] = Entry[T](occupied: true, val: p[1])
    else:
      if firstVacantIndex == -1 and result.entries.len < key:
        firstVacantIndex = result.entries.len
      while result.entries.len < key:
        let oldNext = result.next
        result.next = result.entries.len
        result.entries.add Entry[T](occupied: false, next: oldNext)
      result.entries.add Entry[T](occupied: true, val: p[1])
      inc result.len
  if result.len == result.entries.len:
    result.next = result.entries.len
  elif vacantListBroken:
    result.recreateVacantList()
  elif firstVacantIndex >= 0:
    result.entries[firstVacantIndex].next = result.entries.len
  result.cap = result.entries.len
