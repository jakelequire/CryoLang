proc main() =
  let
    width = 1200'i64
    height = 1200'i64
    maxIterations = 300'i64
  var inside = 0'i64
  for y in 0'i64 ..< height:
    let ci = float64(y) * 2.0 / float64(height) - 1.0
    for x in 0'i64 ..< width:
      let cr = float64(x) * 3.0 / float64(width) - 2.0
      var
        zr = 0.0
        zi = 0.0
        i = 0'i64
      while i < maxIterations and zr * zr + zi * zi <= 4.0:
        let t = zr * zr - zi * zi + cr
        zi = 2.0 * zr * zi + ci
        zr = t
        inc i
      if i == maxIterations:
        inc inside
  echo inside

main()
