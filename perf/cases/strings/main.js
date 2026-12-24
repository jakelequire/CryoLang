function main() {
    const count = 5000000;
    let text = "";
    for (let i = 0; i < count; i++) {
        if (i > 0) {
            text += ",";
        }
        text += String(i);
    }
    let sum = 0;
    let parts = 0;
    for (const part of text.split(",")) {
        sum += parseInt(part, 10);
        parts++;
    }
    console.log(`${text.length} ${parts} ${sum}`);
}

main();
