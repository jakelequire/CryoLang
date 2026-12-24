fn main() {
    let limit: usize = 50_000_000;
    let mut flags: Vec<u8> = vec![1; limit + 1];
    flags[0] = 0;
    flags[1] = 0;
    let mut i: usize = 2;
    while i * i <= limit {
        if flags[i] == 1 {
            let mut j = i * i;
            while j <= limit {
                flags[j] = 0;
                j += i;
            }
        }
        i += 1;
    }
    let mut count: i64 = 0;
    let mut k: usize = 0;
    while k <= limit {
        if flags[k] == 1 {
            count += 1;
        }
        k += 1;
    }
    println!("{}", count);
}
