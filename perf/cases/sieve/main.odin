package main

import "core:fmt"
import "core:slice"

main :: proc() {
	limit := 50_000_000
	flags := make([]u8, limit + 1)
	defer delete(flags)
	slice.fill(flags, 1)
	flags[0] = 0
	flags[1] = 0
	for i := 2; i * i <= limit; i += 1 {
		if flags[i] == 1 {
			for j := i * i; j <= limit; j += i {
				flags[j] = 0
			}
		}
	}
	count: i64 = 0
	for k := 0; k <= limit; k += 1 {
		if flags[k] == 1 {
			count += 1
		}
	}
	fmt.println(count)
}
