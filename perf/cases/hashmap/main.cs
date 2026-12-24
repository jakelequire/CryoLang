using System;
using System.Collections.Generic;

const long operations = 5000000, keySpace = 1000000;
Dictionary<long, long> counts = new Dictionary<long, long>();
long seed = 42;
for (long i = 0; i < operations; i++)
{
    seed = seed * 48271 % 2147483647;
    long key = seed % keySpace;
    counts.TryGetValue(key, out long current);
    counts[key] = current + 1;
}
long checksum = 0;
for (long k = 0; k < keySpace; k++)
{
    if (counts.TryGetValue(k, out long value))
    {
        checksum += value * k;
    }
}
Console.WriteLine($"{counts.Count} {checksum}");
