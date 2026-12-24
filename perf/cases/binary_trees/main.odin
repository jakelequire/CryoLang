package main

import "core:fmt"

Node :: struct {
	left:  ^Node,
	right: ^Node,
}

make_tree :: proc(depth: i64) -> ^Node {
	node := new(Node)
	if depth > 0 {
		node.left = make_tree(depth - 1)
		node.right = make_tree(depth - 1)
	}
	return node
}

check :: proc(node: ^Node) -> i64 {
	count: i64 = 1
	if node.left != nil {
		count += check(node.left)
	}
	if node.right != nil {
		count += check(node.right)
	}
	return count
}

destroy :: proc(node: ^Node) {
	if node.left != nil {
		destroy(node.left)
	}
	if node.right != nil {
		destroy(node.right)
	}
	free(node)
}

main :: proc() {
	total: i64 = 0
	for _ in 0 ..< 100 {
		tree := make_tree(16)
		total += check(tree)
		destroy(tree)
	}
	fmt.println(total)
}
