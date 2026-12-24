package main

import "core:fmt"

main :: proc() {
	operations: i64 = 5_000_000
	key_space: i64 = 1_000_000
	counts := make(map[i64]i64)
	defer delete(counts)
	seed: i64 = 42
	for _ in 0 ..< operations {
		seed = seed * 48271 % 2147483647
		counts[seed % key_space] += 1
	}
	checksum: i64 = 0
	for k in 0 ..< key_space {
		if value, ok := counts[k]; ok {
			checksum += value * k
		}
	}
	fmt.println(len(counts), checksum)
}
