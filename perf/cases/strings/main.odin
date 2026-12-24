package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

main :: proc() {
	count: i64 = 5_000_000
	builder := strings.builder_make()
	defer strings.builder_destroy(&builder)
	for i: i64 = 0; i < count; i += 1 {
		if i > 0 {
			strings.write_byte(&builder, ',')
		}
		strings.write_i64(&builder, i)
	}
	text := strings.to_string(builder)
	sum: i64 = 0
	parts: i64 = 0
	rest := text
	for part in strings.split_iterator(&rest, ",") {
		value, ok := strconv.parse_i64_of_base(part, 10)
		if !ok {
			os.exit(1)
		}
		sum += value
		parts += 1
	}
	fmt.println(len(text), parts, sum)
}
