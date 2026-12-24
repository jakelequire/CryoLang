#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct Node {
    struct Node *left;
    struct Node *right;
} Node;

static Node *make(int64_t depth) {
    Node *node = malloc(sizeof(Node));
    if (!node) {
        abort();
    }
    if (depth == 0) {
        node->left = NULL;
        node->right = NULL;
    } else {
        node->left = make(depth - 1);
        node->right = make(depth - 1);
    }
    return node;
}

static int64_t check(const Node *node) {
    int64_t count = 1;
    if (node->left) {
        count += check(node->left);
    }
    if (node->right) {
        count += check(node->right);
    }
    return count;
}

static void destroy(Node *node) {
    if (node->left) {
        destroy(node->left);
    }
    if (node->right) {
        destroy(node->right);
    }
    free(node);
}

int main(void) {
    int64_t total = 0;
    for (int round = 0; round < 100; round++) {
        Node *tree = make(16);
        total += check(tree);
        destroy(tree);
    }
    printf("%" PRId64 "\n", total);
    return 0;
}
