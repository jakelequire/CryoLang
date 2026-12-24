class Node
  attr_reader :left, :right

  def initialize(left, right)
    @left = left
    @right = right
  end
end

def make(depth)
  return Node.new(nil, nil) if depth == 0
  Node.new(make(depth - 1), make(depth - 1))
end

def check(node)
  count = 1
  count += check(node.left) if node.left
  count += check(node.right) if node.right
  count
end

total = 0
100.times do
  tree = make(16)
  total += check(tree)
end
puts total
