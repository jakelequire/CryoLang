def main():
    limit = 50000000
    flags = bytearray([1]) * (limit + 1)
    flags[0] = 0
    flags[1] = 0
    i = 2
    while i * i <= limit:
        if flags[i] == 1:
            j = i * i
            while j <= limit:
                flags[j] = 0
                j += i
        i += 1
    count = 0
    for k in range(limit + 1):
        if flags[k] == 1:
            count += 1
    print(count)


if __name__ == "__main__":
    main()
