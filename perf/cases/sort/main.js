function main() {
    const count = 8000000;
    const values = new Float64Array(count);
    let seed = 42;
    for (let i = 0; i < count; i++) {
        seed = seed * 48271 % 2147483647;
        values[i] = seed;
    }
    values.sort();
    let checksum = 0;
    for (let k = 0; k < count; k += 1000) {
        checksum += values[k];
    }
    console.log(`${values[0]} ${values[count - 1]} ${checksum}`);
}

main();
