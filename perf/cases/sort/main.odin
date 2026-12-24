package main

import "core:fmt"
import "core:slice"

main :: proc() {
	count := 8_000_000
	values := make([dynamic]i64, 0, count)
	defer delete(values)
	seed: i64 = 42
	for _ in 0 ..< count {
		seed = seed * 48271 % 2147483647
		append(&values, seed)
	}
	slice.sort(values[:])
	checksum: i64 = 0
	for k := 0; k < count; k += 1000 {
		checksum += values[k]
	}
	fmt.println(values[0], values[count - 1], checksum)
}
