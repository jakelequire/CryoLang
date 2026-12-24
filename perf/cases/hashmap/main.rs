use std::collections::HashMap;

fn main() {
    let operations: i64 = 5_000_000;
    let key_space: i64 = 1_000_000;
    let mut counts: HashMap<i64, i64> = HashMap::new();
    let mut seed: i64 = 42;
    for _ in 0..operations {
        seed = seed * 48271 % 2147483647;
        *counts.entry(seed % key_space).or_insert(0) += 1;
    }
    let mut checksum: i64 = 0;
    for k in 0..key_space {
        if let Some(value) = counts.get(&k) {
            checksum += value * k;
        }
    }
    println!("{} {}", counts.len(), checksum);
}
