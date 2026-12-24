package main

import "fmt"

func main() {
	var width int64 = 1200
	var height int64 = 1200
	var maxIterations int64 = 300
	var inside int64 = 0
	for y := int64(0); y < height; y++ {
		ci := float64(y)*2.0/float64(height) - 1.0
		for x := int64(0); x < width; x++ {
			cr := float64(x)*3.0/float64(width) - 2.0
			zr, zi := 0.0, 0.0
			var i int64 = 0
			for i < maxIterations && zr*zr+zi*zi <= 4.0 {
				t := zr*zr - zi*zi + cr
				zi = 2.0*zr*zi + ci
				zr = t
				i++
			}
			if i == maxIterations {
				inside++
			}
		}
	}
	fmt.Println(inside)
}
