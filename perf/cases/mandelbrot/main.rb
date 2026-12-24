def main
  width = 1200
  height = 1200
  max_iterations = 300
  inside = 0
  y = 0
  while y < height
    ci = y.to_f * 2.0 / height.to_f - 1.0
    x = 0
    while x < width
      cr = x.to_f * 3.0 / width.to_f - 2.0
      zr = 0.0
      zi = 0.0
      i = 0
      while i < max_iterations && zr * zr + zi * zi <= 4.0
        t = zr * zr - zi * zi + cr
        zi = 2.0 * zr * zi + ci
        zr = t
        i += 1
      end
      inside += 1 if i == max_iterations
      x += 1
    end
    y += 1
  end
  puts inside
end

main
