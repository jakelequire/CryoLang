function main() {
    const operations = 5000000;
    const keySpace = 1000000;
    const counts = new Map();
    let seed = 42;
    for (let i = 0; i < operations; i++) {
        seed = seed * 48271 % 2147483647;
        const key = seed % keySpace;
        counts.set(key, (counts.get(key) ?? 0) + 1);
    }
    let checksum = 0;
    for (let k = 0; k < keySpace; k++) {
        const value = counts.get(k);
        if (value !== undefined) {
            checksum += value * k;
        }
    }
    console.log(`${counts.size} ${checksum}`);
}

main();
