package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

main :: proc() {
	lines: i64 = 2_000_000
	total: i64 = 0
	for round: i64 = 0; round < 3; round += 1 {
		builder := strings.builder_make()
		defer strings.builder_destroy(&builder)
		for i: i64 = 0; i < lines; i += 1 {
			strings.write_string(&builder, "line ")
			strings.write_i64(&builder, i + round)
			strings.write_byte(&builder, '\n')
		}
		if os.write_entire_file("bench_io.txt", strings.to_string(builder)) != nil {
			os.exit(1)
		}
		content, error := os.read_entire_file("bench_io.txt", context.allocator)
		if error != nil {
			os.exit(1)
		}
		defer delete(content)
		rest := string(content)
		for line in strings.split_lines_iterator(&rest) {
			value, ok := strconv.parse_i64_of_base(line[5:], 10)
			if !ok {
				os.exit(1)
			}
			total += value
		}
	}
	os.remove("bench_io.txt")
	fmt.println(total)
}
