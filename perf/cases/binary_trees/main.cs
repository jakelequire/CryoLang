using System;

static Node Make(long depth)
{
    if (depth == 0)
    {
        return new Node(null, null);
    }
    return new Node(Make(depth - 1), Make(depth - 1));
}

static long Check(Node node)
{
    long count = 1;
    if (node.Left != null)
    {
        count += Check(node.Left);
    }
    if (node.Right != null)
    {
        count += Check(node.Right);
    }
    return count;
}

long total = 0;
for (int round = 0; round < 100; round++)
{
    Node tree = Make(16);
    total += Check(tree);
}
Console.WriteLine(total);

sealed class Node
{
    public readonly Node Left;
    public readonly Node Right;

    public Node(Node left, Node right)
    {
        Left = left;
        Right = right;
    }
}
