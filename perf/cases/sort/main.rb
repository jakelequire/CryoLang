def main
  count = 8_000_000
  values = []
  seed = 42
  count.times do
    seed = seed * 48271 % 2147483647
    values << seed
  end
  values.sort!
  checksum = 0
  k = 0
  while k < count
    checksum += values[k]
    k += 1000
  end
  puts "#{values[0]} #{values[count - 1]} #{checksum}"
end

main
