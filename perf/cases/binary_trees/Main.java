public class Main {
    static final class Node {
        final Node left;
        final Node right;

        Node(Node left, Node right) {
            this.left = left;
            this.right = right;
        }
    }

    static Node make(long depth) {
        if (depth == 0) {
            return new Node(null, null);
        }
        return new Node(make(depth - 1), make(depth - 1));
    }

    static long check(Node node) {
        long count = 1;
        if (node.left != null) {
            count += check(node.left);
        }
        if (node.right != null) {
            count += check(node.right);
        }
        return count;
    }

    public static void main(String[] args) {
        long total = 0;
        for (int round = 0; round < 100; round++) {
            Node tree = make(16);
            total += check(tree);
        }
        System.out.println(total);
    }
}
