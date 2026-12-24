def main
  lines = 2_000_000
  total = 0
  3.times do |round|
    text = +""
    lines.times do |i|
      text << "line " << (i + round).to_s << "\n"
    end
    File.binwrite("bench_io.txt", text)
    content = File.binread("bench_io.txt")
    content.each_line do |line|
      total += line[5..].to_i
    end
  end
  File.delete("bench_io.txt")
  puts total
end

main
