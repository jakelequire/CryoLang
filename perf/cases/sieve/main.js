function main() {
    const limit = 50000000;
    const flags = new Uint8Array(limit + 1).fill(1);
    flags[0] = 0;
    flags[1] = 0;
    for (let i = 2; i * i <= limit; i++) {
        if (flags[i] === 1) {
            for (let j = i * i; j <= limit; j += i) {
                flags[j] = 0;
            }
        }
    }
    let count = 0;
    for (let k = 0; k <= limit; k++) {
        if (flags[k] === 1) {
            count++;
        }
    }
    console.log(String(count));
}

main();
