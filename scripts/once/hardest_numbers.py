"""For each power of ten an f64 is read with, the whole numbers of 16 digits whose product with it is nearest below and above
the point halfway between two floats: writes tests/tests/stdlib/float_text_powers.cryo."""
from fractions import Fraction as F
import math
LOW, HIGH = 5 * 10 ** 15, 10 ** 16
def flog2(q):
    e = q.numerator.bit_length() - q.denominator.bit_length()
    return e - 1 if F(2) ** e > q else e
def hard(p):
    ten = F(10) ** p
    best = {}
    for lo, hi in ((LOW, HIGH),):
        E = flog2(ten * lo)
        # the binade that holds most of the range
        E2 = E + 1
        a1 = math.ceil(F(2) ** E2 / ten)
        if a1 >= hi: a, b, e = lo, hi, E
        elif a1 - lo >= hi - a1: a, b, e = lo, a1, E
        else: a, b, e = a1, hi, E2
        if e > 1023: return None
        e = max(e, -1022)
        beta = 2 * ten / F(2) ** (e - 52)   # w * beta is an odd number at a halfway point
        if beta < F(1, 2 ** 40) or b - a < 100: pass
        # convergents of beta
        x = beta; h0, k0, h1, k1 = 0, 1, 1, 0; conv = []
        while True:
            n = x.numerator // x.denominator
            h0, k0, h1, k1 = h1, k1, n * h1 + h0, n * k1 + k0
            conv.append((h1, k1))
            if k1 > b or x == n: break
            x = 1 / (x - n)
        for i in range(max(0, len(conv) - 8), len(conv) - 1):
            (ha, ka), (hb, kb) = conv[i], conv[i + 1]
            for c in range(-6, 60):
                # w = c * ka + d * kb in [a, b)
                if kb == 0: continue
                d0 = (a - c * ka) // kb
                for d in range(d0, d0 + 24):
                    w = c * ka + d * kb
                    if a <= w < b and w % 10:
                        h = c * ha + d * hb
                        if h & 1:
                            err = w * beta - h
                            if err == 0: continue
                            s = err > 0
                            if s not in best or abs(err) < best[s][0]: best[s] = (abs(err), w)
    return best
rows = []; worst = {}
for p in range(-342 + 3, 293):
    b = hard(p)
    if not b or len(b) != 2: print("none", p); rows.append((0, 0)); continue
    for s in b:
        # relative to the value: err / (w * beta)
        worst[p, s] = float(-math.log2(b[s][0]))
    rows.append((b[False][1], b[True][1]))
v = sorted(worst.items(), key=lambda t: t[1]); print("least hard (bits):", v[:5], "most:", v[-2:], len(rows))
out = ["""///! Each power of ten that reading an `f64` multiplies by, checked with the two
///! numbers of 16 digits that ask most of it: their products are the nearest
///! ones below and above a point halfway between two floats, so a power that is
///! a little wrong takes one of them to the wrong float.

![config(testing)]
namespace CryoTests::Tests::Stdlib::FloatTextPowers;

import std::core::result::{ Result };
import std::collections::string::{ String };
import std::test::error::{ TestError };
import std::test::assert::{ expect };

/// The power of ten of the first two numbers; each two after them belong to the
/// next one.
const FIRST_POWER: i64 = %d;

/// The same number is written with three zeros more, which reads it through
/// another power of ten.
![test]
function a_number_is_read_the_same_through_two_powers() -> Result<(), TestError> {
    for (mut i: i64 = 0; i < %d; i++) {
        const digits: u64 = HARDEST[i];
        if (digits == 0) { continue; }
        const power: i64 = FIRST_POWER + i / 2;
        const short: String = f"{digits}e{power}";
        const long: String = f"{digits}000e{power - 3}";
        expect(f64::try_from(short.as_str()).unwrap_or(f64::NAN) == f64::try_from(long.as_str()).unwrap_or(f64::NAN), short.as_str())?;
    }
    return Result::Ok(());
}

const HARDEST: [u64; %d] = [""" % (-339, 2 * len(rows), 2 * len(rows))]
flat = [x for r in rows for x in r]
for i in range(0, len(flat), 6): out.append("    " + ", ".join(map(str, flat[i:i + 6])) + ",")
out.append("];")
open("tests/tests/stdlib/float_text_powers.cryo", "w", newline="\n").write("\n".join(out) + "\n")
