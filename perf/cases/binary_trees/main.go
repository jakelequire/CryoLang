package main

import "fmt"

type Node struct {
	left  *Node
	right *Node
}

func makeTree(depth int64) *Node {
	if depth == 0 {
		return &Node{}
	}
	return &Node{left: makeTree(depth - 1), right: makeTree(depth - 1)}
}

func check(node *Node) int64 {
	var count int64 = 1
	if node.left != nil {
		count += check(node.left)
	}
	if node.right != nil {
		count += check(node.right)
	}
	return count
}

func main() {
	var total int64 = 0
	for round := 0; round < 100; round++ {
		tree := makeTree(16)
		total += check(tree)
	}
	fmt.Println(total)
}
