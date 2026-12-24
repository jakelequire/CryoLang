type Node = ref object
  left, right: Node

proc make(depth: int64): Node =
  if depth == 0:
    return Node()
  Node(left: make(depth - 1), right: make(depth - 1))

proc check(node: Node): int64 =
  result = 1
  if node.left != nil:
    result += check(node.left)
  if node.right != nil:
    result += check(node.right)

proc main() =
  var total = 0'i64
  for round in 0 ..< 100:
    let tree = make(16)
    total += check(tree)
  echo total

main()
