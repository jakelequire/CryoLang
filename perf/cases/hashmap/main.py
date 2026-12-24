def main():
    operations = 5000000
    key_space = 1000000
    counts = {}
    seed = 42
    for _ in range(operations):
        seed = seed * 48271 % 2147483647
        key = seed % key_space
        counts[key] = counts.get(key, 0) + 1
    checksum = 0
    for k in range(key_space):
        value = counts.get(k)
        if value is not None:
            checksum += value * k
    print(len(counts), checksum)


if __name__ == "__main__":
    main()
