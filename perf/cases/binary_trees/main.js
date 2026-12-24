class Node {
    constructor(left, right) {
        this.left = left;
        this.right = right;
    }
}

function make(depth) {
    if (depth === 0) {
        return new Node(null, null);
    }
    return new Node(make(depth - 1), make(depth - 1));
}

function check(node) {
    let count = 1;
    if (node.left !== null) {
        count += check(node.left);
    }
    if (node.right !== null) {
        count += check(node.right);
    }
    return count;
}

function main() {
    let total = 0;
    for (let round = 0; round < 100; round++) {
        const tree = make(16);
        total += check(tree);
    }
    console.log(String(total));
}

main();
