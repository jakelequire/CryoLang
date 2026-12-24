import std/algorithm

proc main() =
  let count = 8_000_000
  var values = newSeqOfCap[int64](count)
  var seed = 42'i64
  for i in 0 ..< count:
    seed = seed * 48271 mod 2147483647
    values.add(seed)
  values.sort()
  var checksum = 0'i64
  for k in countup(0, count - 1, 1000):
    checksum += values[k]
  echo values[0], " ", values[count - 1], " ", checksum

main()
