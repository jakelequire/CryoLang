#include <cstdint>
#include <iostream>
#include <memory>

struct Node {
    std::unique_ptr<Node> left;
    std::unique_ptr<Node> right;
};

static std::unique_ptr<Node> make(std::int64_t depth) {
    auto node = std::make_unique<Node>();
    if (depth > 0) {
        node->left = make(depth - 1);
        node->right = make(depth - 1);
    }
    return node;
}

static std::int64_t check(const Node &node) {
    std::int64_t count = 1;
    if (node.left) {
        count += check(*node.left);
    }
    if (node.right) {
        count += check(*node.right);
    }
    return count;
}

int main() {
    std::int64_t total = 0;
    for (int round = 0; round < 100; round++) {
        auto tree = make(16);
        total += check(*tree);
    }
    std::cout << total << "\n";
}
