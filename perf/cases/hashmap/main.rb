def main
  operations = 5_000_000
  key_space = 1_000_000
  counts = Hash.new(0)
  seed = 42
  operations.times do
    seed = seed * 48271 % 2147483647
    counts[seed % key_space] += 1
  end
  checksum = 0
  key_space.times do |k|
    value = counts.fetch(k, nil)
    checksum += value * k if value
  end
  puts "#{counts.size} #{checksum}"
end

main
