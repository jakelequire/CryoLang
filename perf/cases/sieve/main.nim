import std/sequtils

proc main() =
  let limit = 50_000_000
  var flags = newSeqWith(limit + 1, 1'u8)
  flags[0] = 0
  flags[1] = 0
  var i = 2
  while i * i <= limit:
    if flags[i] == 1:
      var j = i * i
      while j <= limit:
        flags[j] = 0
        j += i
    inc i
  var count = 0'i64
  for k in 0 .. limit:
    if flags[k] == 1:
      inc count
  echo count

main()
