import std/tables

proc main() =
  let
    operations = 5_000_000'i64
    keySpace = 1_000_000'i64
  var counts = initTable[int64, int64]()
  var seed = 42'i64
  for i in 0'i64 ..< operations:
    seed = seed * 48271 mod 2147483647
    counts.mgetOrPut(seed mod keySpace, 0) += 1
  var checksum = 0'i64
  for k in 0'i64 ..< keySpace:
    counts.withValue(k, value):
      checksum += value[] * k
  echo counts.len, " ", checksum

main()
