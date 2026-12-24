def main
  limit = 50_000_000
  flags = "\x01".b * (limit + 1)
  flags.setbyte(0, 0)
  flags.setbyte(1, 0)
  i = 2
  while i * i <= limit
    if flags.getbyte(i) == 1
      j = i * i
      while j <= limit
        flags.setbyte(j, 0)
        j += i
      end
    end
    i += 1
  end
  count = 0
  k = 0
  while k <= limit
    count += 1 if flags.getbyte(k) == 1
    k += 1
  end
  puts count
end

main
