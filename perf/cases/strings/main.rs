use std::fmt::Write;

fn main() {
    let count: i64 = 5_000_000;
    let mut text = String::new();
    for i in 0..count {
        if i > 0 {
            text.push(',');
        }
        write!(text, "{}", i).unwrap();
    }
    let mut sum: i64 = 0;
    let mut parts: i64 = 0;
    for part in text.split(',') {
        sum += part.parse::<i64>().unwrap();
        parts += 1;
    }
    println!("{} {} {}", text.len(), parts, sum);
}
