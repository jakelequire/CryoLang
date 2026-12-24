function main() {
    const width = 1200;
    const height = 1200;
    const maxIterations = 300;
    let inside = 0;
    for (let y = 0; y < height; y++) {
        const ci = y * 2.0 / height - 1.0;
        for (let x = 0; x < width; x++) {
            const cr = x * 3.0 / width - 2.0;
            let zr = 0.0;
            let zi = 0.0;
            let i = 0;
            while (i < maxIterations && zr * zr + zi * zi <= 4.0) {
                const t = zr * zr - zi * zi + cr;
                zi = 2.0 * zr * zi + ci;
                zr = t;
                i++;
            }
            if (i === maxIterations) {
                inside++;
            }
        }
    }
    console.log(String(inside));
}

main();
