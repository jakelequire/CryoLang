class Node:
    __slots__ = ("left", "right")

    def __init__(self, left, right):
        self.left = left
        self.right = right


def make(depth):
    if depth == 0:
        return Node(None, None)
    return Node(make(depth - 1), make(depth - 1))


def check(node):
    count = 1
    if node.left is not None:
        count += check(node.left)
    if node.right is not None:
        count += check(node.right)
    return count


def main():
    total = 0
    for _ in range(100):
        tree = make(16)
        total += check(tree)
    print(total)


if __name__ == "__main__":
    main()
