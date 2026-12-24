def main
  count = 5_000_000
  text = +""
  count.times do |i|
    text << "," if i > 0
    text << i.to_s
  end
  sum = 0
  parts = 0
  text.split(",").each do |part|
    sum += part.to_i
    parts += 1
  end
  puts "#{text.length} #{parts} #{sum}"
end

main
