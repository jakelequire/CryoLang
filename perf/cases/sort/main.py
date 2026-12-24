def main():
    count = 8000000
    values = []
    seed = 42
    for _ in range(count):
        seed = seed * 48271 % 2147483647
        values.append(seed)
    values.sort()
    checksum = 0
    for k in range(0, count, 1000):
        checksum += values[k]
    print(values[0], values[count - 1], checksum)


if __name__ == "__main__":
    main()
