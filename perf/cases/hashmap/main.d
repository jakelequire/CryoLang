import std.stdio;

void main()
{
    const long operations = 5_000_000, keySpace = 1_000_000;
    long[long] counts;
    long seed = 42;
    for (long i = 0; i < operations; i++)
    {
        seed = seed * 48_271 % 2_147_483_647;
        counts[seed % keySpace]++;
    }
    long checksum = 0;
    for (long k = 0; k < keySpace; k++)
    {
        if (auto value = k in counts)
            checksum += *value * k;
    }
    writeln(counts.length, " ", checksum);
}
