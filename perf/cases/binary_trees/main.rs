struct Node {
    left: Option<Box<Node>>,
    right: Option<Box<Node>>,
}

fn make(depth: i64) -> Box<Node> {
    if depth == 0 {
        return Box::new(Node { left: None, right: None });
    }
    Box::new(Node { left: Some(make(depth - 1)), right: Some(make(depth - 1)) })
}

fn check(node: &Node) -> i64 {
    let mut count = 1;
    if let Some(child) = &node.left {
        count += check(child);
    }
    if let Some(child) = &node.right {
        count += check(child);
    }
    count
}

fn main() {
    let mut total: i64 = 0;
    for _ in 0..100 {
        let tree = make(16);
        total += check(&tree);
    }
    println!("{}", total);
}
