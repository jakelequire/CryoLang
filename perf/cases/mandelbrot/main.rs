fn main() {
    let width: i64 = 1200;
    let height: i64 = 1200;
    let max_iterations: i64 = 300;
    let mut inside: i64 = 0;
    let mut y: i64 = 0;
    while y < height {
        let ci: f64 = (y as f64) * 2.0 / (height as f64) - 1.0;
        let mut x: i64 = 0;
        while x < width {
            let cr: f64 = (x as f64) * 3.0 / (width as f64) - 2.0;
            let mut zr: f64 = 0.0;
            let mut zi: f64 = 0.0;
            let mut i: i64 = 0;
            while i < max_iterations && zr * zr + zi * zi <= 4.0 {
                let t = zr * zr - zi * zi + cr;
                zi = 2.0 * zr * zi + ci;
                zr = t;
                i += 1;
            }
            if i == max_iterations {
                inside += 1;
            }
            x += 1;
        }
        y += 1;
    }
    println!("{}", inside);
}
