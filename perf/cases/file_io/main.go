package main

import (
	"fmt"
	"os"
	"strconv"
	"strings"
)

func main() {
	var lines int64 = 2000000
	var total int64 = 0
	for round := int64(0); round < 3; round++ {
		var text strings.Builder
		for i := int64(0); i < lines; i++ {
			text.WriteString("line ")
			text.WriteString(strconv.FormatInt(i+round, 10))
			text.WriteByte('\n')
		}
		if err := os.WriteFile("bench_io.txt", []byte(text.String()), 0644); err != nil {
			panic(err)
		}
		data, err := os.ReadFile("bench_io.txt")
		if err != nil {
			panic(err)
		}
		content := string(data)
		for line := range strings.SplitSeq(strings.TrimSuffix(content, "\n"), "\n") {
			value, err := strconv.ParseInt(line[5:], 10, 64)
			if err != nil {
				panic(err)
			}
			total += value
		}
	}
	if err := os.Remove("bench_io.txt"); err != nil {
		panic(err)
	}
	fmt.Println(total)
}
