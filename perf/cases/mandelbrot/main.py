def main():
    width = 1200
    height = 1200
    max_iterations = 300
    inside = 0
    for y in range(height):
        ci = float(y) * 2.0 / float(height) - 1.0
        for x in range(width):
            cr = float(x) * 3.0 / float(width) - 2.0
            zr = 0.0
            zi = 0.0
            i = 0
            while i < max_iterations and zr * zr + zi * zi <= 4.0:
                t = zr * zr - zi * zi + cr
                zi = 2.0 * zr * zi + ci
                zr = t
                i += 1
            if i == max_iterations:
                inside += 1
    print(inside)


if __name__ == "__main__":
    main()
