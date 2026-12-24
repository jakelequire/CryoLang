import std/[os, strutils]

proc main() =
  let lines = 2_000_000'i64
  var total = 0'i64
  for round in 0'i64 ..< 3:
    var text = ""
    for i in 0'i64 ..< lines:
      text.add("line ")
      text.addInt(i + round)
      text.add('\n')
    writeFile("bench_io.txt", text)
    let content = readFile("bench_io.txt")
    for line in content.splitLines():
      if line.len > 0:
        total += parseBiggestInt(line[5 .. ^1])
  removeFile("bench_io.txt")
  echo total

main()
