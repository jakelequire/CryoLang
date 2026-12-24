import os


def main():
    lines = 2000000
    total = 0
    for round_index in range(3):
        pieces = []
        for i in range(lines):
            pieces.append("line " + str(i + round_index) + "\n")
        with open("bench_io.txt", "w", encoding="utf-8", newline="") as handle:
            handle.write("".join(pieces))
        with open("bench_io.txt", "r", encoding="utf-8", newline="") as handle:
            content = handle.read()
        for line in content.splitlines():
            total += int(line[5:])
    os.remove("bench_io.txt")
    print(total)


if __name__ == "__main__":
    main()
