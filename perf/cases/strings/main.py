def main():
    count = 5000000
    pieces = []
    for i in range(count):
        pieces.append(str(i))
    text = ",".join(pieces)
    total = 0
    parts = 0
    for part in text.split(","):
        total += int(part)
        parts += 1
    print(len(text), parts, total)


if __name__ == "__main__":
    main()
