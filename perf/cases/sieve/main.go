package main

import "fmt"

func main() {
	limit := 50000000
	flags := make([]uint8, limit+1)
	for k := range flags {
		flags[k] = 1
	}
	flags[0] = 0
	flags[1] = 0
	for i := 2; i*i <= limit; i++ {
		if flags[i] == 1 {
			for j := i * i; j <= limit; j += i {
				flags[j] = 0
			}
		}
	}
	var count int64 = 0
	for k := 0; k <= limit; k++ {
		if flags[k] == 1 {
			count++
		}
	}
	fmt.Println(count)
}
