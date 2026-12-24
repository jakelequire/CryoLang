package main

import (
	"fmt"
	"strconv"
	"strings"
)

func main() {
	var count int64 = 5000000
	var text strings.Builder
	for i := int64(0); i < count; i++ {
		if i > 0 {
			text.WriteByte(',')
		}
		text.WriteString(strconv.FormatInt(i, 10))
	}
	s := text.String()
	var sum int64 = 0
	var parts int64 = 0
	for part := range strings.SplitSeq(s, ",") {
		value, err := strconv.ParseInt(part, 10, 64)
		if err != nil {
			panic(err)
		}
		sum += value
		parts++
	}
	fmt.Println(len(s), parts, sum)
}
