## Tests for slab, ported from the slab crate's own test suite
## (tests/slab.rs), adapted to the Nim API.
import std/[syncio, assertions, opt]
import slab

proc main =
  # insert_get_remove_one
  block:
    var s = initSlab[int]()
    assert s.isEmpty
    let key = s.insert(10)
    assert s[key] == 10
    assert s.get(key).get(0) == 10
    assert not s.isEmpty
    assert s.contains(key)
    assert s.remove(key) == 10
    assert not s.contains(key)
    assert s.get(key).isNone

  # insert_get_many (capacity semantics: 10 inserts stay at capacity 10)
  block:
    var s = initSlabWithCapacity[int](10)
    for i in 0 ..< 10:
      let key = s.insert(i + 10)
      assert s[key] == i + 10
    assert s.capacity == 10

  # insert_get_remove_many (churn; keys reused, values tracked)
  block:
    var s = initSlabWithCapacity[int](10)
    for i in 0 ..< 10:
      var keys: seq[int] = newSeq[int]()
      var vals: seq[int] = newSeq[int]()
      for j in 0 ..< 10:
        let val = (i * 10) + j
        keys.add s.insert(val)
        vals.add val
        assert s[keys[j]] == val
      for j in 0 ..< keys.len:
        assert s.remove(keys[j]) == vals[j]

  # slab_get_mut / []=
  block:
    var s = initSlab[int]()
    let key = s.insert(1)
    s[key] = 2
    assert s[key] == 2
    s.getMut(key) = 3
    assert s[key] == 3

  # vacant_key
  block:
    var s = initSlab[int]()
    assert s.vacantKey == 0
    discard s.insert(0)
    assert s.vacantKey == 1
    discard s.insert(1)
    discard s.remove(0)
    assert s.vacantKey == 0

  # retain
  block:
    var s = initSlabWithCapacity[int](2)
    let key1 = s.insert(0)
    let key2 = s.insert(1)
    s.retain(proc(k: int; v: int): bool = v mod 2 == 0)
    assert s.len == 1
    assert s[key1] == 0
    assert not s.contains(key2)
    let key = s.insert(123)
    assert key == key2
    assert s.len == 2
    let key3 = s.insert(345)
    assert key3 == 2

  # iteration (iter / into_iter)
  block:
    var s = initSlab[int]()
    for i in 0 ..< 4: discard s.insert(i)
    var total = 0
    for (k, v) in s.pairs:
      assert k == v
      total += v
    assert total == 6
    discard s.remove(1)
    var acc: seq[int] = newSeq[int]()
    for v in s.items: acc.add v
    assert acc == @[0, 2, 3]

  # from pairs: new_in_order + duplicates
  block:
    var s = initSlabFromPairs[char](@[(0, 'a'), (1, 'a'), (1, 'b'), (0, 'b'), (9, 'a'), (0, 'c')])
    assert s.len == 3
    assert s[0] == 'c'
    assert s[1] == 'b'
    assert s[9] == 'a'
    assert s.get(5).isNone
    assert s.vacantKey == 8

  # from pairs: issue_100 key-allocation vectors
  block:
    var s = initSlabFromPairs[int](@[(1, 0)])
    assert s.len == 1
    assert s.insert(0) == 0
    assert s.insert(0) == 2
    assert s.insert(0) == 3
  block:
    var s = initSlabFromPairs[int](@[(1, 0), (2, 0)])
    assert s.len == 2
    assert s.insert(0) == 0
    assert s.insert(0) == 3
    assert s.insert(0) == 4
  block:
    var s = initSlabFromPairs[int](@[(1, 0), (3, 0)])
    assert s.len == 2
    assert s.insert(0) == 2
    assert s.insert(0) == 0
    assert s.insert(0) == 4
  block:
    var s = initSlabFromPairs[int](@[(0, 0), (2, 0), (3, 0), (5, 0)])
    assert s.len == 4
    assert s.insert(0) == 4
    assert s.insert(0) == 1
    assert s.insert(0) == 6

  # from pairs unordered: iteration order
  block:
    var s = initSlabFromPairs[string](@[(1, "one"), (50, "fifty"), (3, "three"), (20, "twenty")])
    assert s.len == 4
    assert s.vacantKey == 0
    var acc: seq[string] = newSeq[string]()
    for (k, v) in s.pairs: acc.add v
    assert acc == @["one", "three", "twenty", "fifty"]

  # clear
  block:
    var s = initSlab[int]()
    for i in 0 ..< 4: discard s.insert(i)
    s.clear()
    assert s.isEmpty
    assert s.len == 0

  # drain
  block:
    var s = initSlab[int]()
    for i in 0 ..< 3: discard s.insert(i)
    let vals = s.drain()
    assert vals == @[0, 1, 2]
    assert s.isEmpty

  # try_remove twice
  block:
    var s = initSlab[int]()
    let key = s.insert(1)
    assert s.tryRemove(key).get(0) == 1
    assert s.tryRemove(key).isNone
    assert s.get(key).isNone

  # shrink_to_fit_doesnt_move
  block:
    var s = initSlabWithCapacity[string](8)
    discard s.insert("foo")
    let bar = s.insert("bar")
    discard s.insert("baz")
    let quux = s.insert("quux")
    discard s.remove(quux)
    discard s.remove(bar)
    s.shrinkToFit()
    assert s.len == 2
    assert s.get(0).get("") == "foo"
    assert s.get(2).get("") == "baz"
    assert s.vacantKey == bar

  # getOrDefault
  block:
    var s = initSlab[int]()
    let k = s.insert(5)
    assert s.getOrDefault(k, -1) == 5
    assert s.getOrDefault(99, -1) == -1

  echo "slab: all tests passed"

main()
