package main

import (
	"fmt"
	"slices"
)

func main() {
	count := 8000000
	values := make([]int64, 0, count)
	var seed int64 = 42
	for i := 0; i < count; i++ {
		seed = seed * 48271 % 2147483647
		values = append(values, seed)
	}
	slices.Sort(values)
	var checksum int64 = 0
	for k := 0; k < count; k += 1000 {
		checksum += values[k]
	}
	fmt.Println(values[0], values[count-1], checksum)
}
