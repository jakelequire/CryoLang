const fs = require("fs");

function main() {
    const lines = 2000000;
    let total = 0;
    for (let round = 0; round < 3; round++) {
        const parts = [];
        for (let i = 0; i < lines; i++) {
            parts.push("line " + (i + round) + "\n");
        }
        fs.writeFileSync("bench_io.txt", parts.join(""));
        const content = fs.readFileSync("bench_io.txt", "utf8");
        for (const line of content.split("\n")) {
            if (line.length > 0) {
                total += parseInt(line.substring(5), 10);
            }
        }
    }
    fs.unlinkSync("bench_io.txt");
    console.log(String(total));
}

main();
