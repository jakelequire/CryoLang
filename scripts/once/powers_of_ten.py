"""Proves that 128 bits of each power of ten are enough for the shortest text of every f64 and f32, and writes the table
std::core::float_text holds. python powers_of_ten.py --write FILE"""
import sys
LOW, HIGH = -342, 324

def floor_log2_pow10(e): return (e * 1741647) >> 19
def row(k):
    """10^k as g * 2^(floor_log2 - 127), g of 128 bits, rounded up."""
    s = 127 - floor_log2_pow10(k)
    num, den = (10 ** k, 1) if k >= 0 else (1, 10 ** -k)
    if s >= 0: num <<= s
    else: den <<= -s
    g = -(-num // den)
    assert 1 << 127 <= g < 1 << 128, k
    return g

def extremes(a, m, n):
    """The least non-zero and the greatest a*c mod m, 1 <= c <= n."""
    a %= m
    if a == 0: return None
    # lo: least residue reached, with its c; hi: m minus greatest residue, with its c.
    lo, cl, hi, ch = a, 1, m - a, 1
    best_lo, best_hi = a, m - a
    while True:
        # subtract hi from lo as often as fits
        if lo >= hi:
            t = lo // hi
            if lo - t * hi == 0: t -= 1
            t = min(t, (n - cl) // ch)
            if t <= 0:
                if lo % hi == 0 and lo // hi == 1: break
                break
            lo -= t * hi; cl += t * ch; best_lo = lo
        else:
            t = hi // lo
            if hi - t * lo == 0: t -= 1
            t = min(t, (n - ch) // cl)
            if t <= 0: break
            hi -= t * lo; ch += t * cl; best_hi = hi
    return best_lo, best_hi

# control of `extremes` against a plain count
import random
random.seed(1)
for _ in range(3000):
    m = random.randrange(2, 400); a = random.randrange(0, m); n = random.randrange(1, 200)
    seen = [a * c % m for c in range(1, n + 1)]
    r = extremes(a, m, n)
    nz = [x for x in seen if x]
    if r is None: assert not nz; continue
    assert r[0] == min(nz) and m - r[1] == max(seen), (a, m, n, r, min(nz), max(seen))

checked = 0
for q in range(-1074, 972):
    for closer in (0, 1):
        k = (q * 1262611 - (524031 if closer else 0)) >> 22
        h = q + floor_log2_pow10(-k) + 1
        assert 1 <= h <= 4, (q, h)
        # Y = c * 2^h * G / 2^128, G = 10^-k * 2^(127 - floor_log2)
        s = h + 127 - floor_log2_pow10(-k) - 128
        num, den = (10 ** -k, 1) if k <= 0 else (1, 10 ** k)
        if s >= 0: num <<= s
        else: den <<= -s
        # The code asks about 4c - 2, 4c and 4c + 2, c of 53 bits, all even; and about 4c - 1 for the
        # one c of a power of two, 2^52 in an f64 and 2^23 in an f32.
        if closer:
            for c in (4 * 2 ** 52 - 1, 4 * 2 ** 23 - 1):
                rest = num * c % den
                assert rest == 0 or (rest * 2 ** 64 >= den and (den - rest) * 2 ** 64 >= den), (q, c)
        assert (2 << 54) << h < 1 << 64
        r = extremes(num, den, 1 << 54)  # half of what is computed: only whether it is at an even number is asked
        if r is None: continue
        lo, hi = r
        assert 2 * lo * 2 ** 64 >= den and 2 * hi * 2 ** 64 >= den, (q, closer, k)
        checked += 1
print("proved for", checked, "exponents")
if "--write" in sys.argv:
    rows = [row(k) for k in range(LOW, HIGH + 1)]
    out = open(sys.argv[sys.argv.index("--write") + 1], "w", newline="\n")
    for g in rows: out.write(f"    0x{g >> 64:016X}, 0x{g & (1 << 64) - 1:016X},\n")
    print(len(rows), "rows")
