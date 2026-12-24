import std.algorithm : sort;
import std.array : appender;
import std.stdio;

void main()
{
    const size_t count = 8_000_000;
    auto builder = appender!(long[]);
    builder.reserve(count);
    long seed = 42;
    for (size_t i = 0; i < count; i++)
    {
        seed = seed * 48_271 % 2_147_483_647;
        builder.put(seed);
    }
    auto values = builder[];
    values.sort();
    long checksum = 0;
    for (size_t k = 0; k < count; k += 1000)
        checksum += values[k];
    writeln(values[0], " ", values[count - 1], " ", checksum);
}
