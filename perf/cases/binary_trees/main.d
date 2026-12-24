import std.stdio;

final class Node
{
    Node left;
    Node right;
}

Node make(long depth)
{
    auto node = new Node;
    if (depth > 0)
    {
        node.left = make(depth - 1);
        node.right = make(depth - 1);
    }
    return node;
}

long check(const Node node)
{
    long count = 1;
    if (node.left !is null)
        count += check(node.left);
    if (node.right !is null)
        count += check(node.right);
    return count;
}

void main()
{
    long total = 0;
    foreach (round; 0 .. 100)
    {
        auto tree = make(16);
        total += check(tree);
    }
    writeln(total);
}
