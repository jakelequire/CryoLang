fn main() {
    let count: usize = 8_000_000;
    let mut values: Vec<i64> = Vec::with_capacity(count);
    let mut seed: i64 = 42;
    for _ in 0..count {
        seed = seed * 48271 % 2147483647;
        values.push(seed);
    }
    values.sort();
    let mut checksum: i64 = 0;
    let mut k = 0;
    while k < count {
        checksum += values[k];
        k += 1000;
    }
    println!("{} {} {}", values[0], values[count - 1], checksum);
}
