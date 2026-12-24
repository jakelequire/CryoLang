package main

import "core:fmt"

main :: proc() {
	width: i64 = 1200
	height: i64 = 1200
	max_iterations: i64 = 300
	inside: i64 = 0
	for y: i64 = 0; y < height; y += 1 {
		ci := f64(y) * 2.0 / f64(height) - 1.0
		for x: i64 = 0; x < width; x += 1 {
			cr := f64(x) * 3.0 / f64(width) - 2.0
			zr: f64 = 0.0
			zi: f64 = 0.0
			i: i64 = 0
			for i < max_iterations && zr * zr + zi * zi <= 4.0 {
				t := zr * zr - zi * zi + cr
				zi = 2.0 * zr * zi + ci
				zr = t
				i += 1
			}
			if i == max_iterations {
				inside += 1
			}
		}
	}
	fmt.println(inside)
}
