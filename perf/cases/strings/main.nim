import std/[strutils, parseutils]

proc main() =
  let count = 5_000_000'i64
  var text = ""
  for i in 0'i64 ..< count:
    if i > 0:
      text.add(',')
    text.addInt(i)
  var
    sum = 0'i64
    parts = 0'i64
  for part in text.split(','):
    sum += parseBiggestInt(part)
    inc parts
  echo text.len, " ", parts, " ", sum

main()
