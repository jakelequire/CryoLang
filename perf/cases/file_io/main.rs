use std::fmt::Write;
use std::fs;

fn main() {
    let lines: i64 = 2_000_000;
    let mut total: i64 = 0;
    for round in 0..3 {
        let mut text = String::new();
        for i in 0..lines {
            text.push_str("line ");
            write!(text, "{}", i + round).unwrap();
            text.push('\n');
        }
        fs::write("bench_io.txt", &text).unwrap();
        let content = fs::read_to_string("bench_io.txt").unwrap();
        for line in content.lines() {
            total += line[5..].parse::<i64>().unwrap();
        }
    }
    fs::remove_file("bench_io.txt").unwrap();
    println!("{}", total);
}
