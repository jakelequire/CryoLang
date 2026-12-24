import sys


def fib(n):
    if n < 2:
        return n
    return fib(n - 1) + fib(n - 2)


if __name__ == "__main__":
    sys.setrecursionlimit(10000)
    print(fib(40))
