package main

import "fmt"

func main() {
	var operations int64 = 5000000
	var keySpace int64 = 1000000
	counts := make(map[int64]int64)
	var seed int64 = 42
	for i := int64(0); i < operations; i++ {
		seed = seed * 48271 % 2147483647
		counts[seed%keySpace]++
	}
	var checksum int64 = 0
	for k := int64(0); k < keySpace; k++ {
		if value, ok := counts[k]; ok {
			checksum += value * k
		}
	}
	fmt.Println(len(counts), checksum)
}
