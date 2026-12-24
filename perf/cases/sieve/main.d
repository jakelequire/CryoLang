import std.stdio;

void main()
{
    const size_t limit = 50_000_000;
    auto flags = new ubyte[limit + 1];
    flags[] = 1;
    flags[0] = 0;
    flags[1] = 0;
    for (size_t i = 2; i * i <= limit; i++)
    {
        if (flags[i] == 1)
        {
            for (size_t j = i * i; j <= limit; j += i)
                flags[j] = 0;
        }
    }
    long count = 0;
    for (size_t k = 0; k <= limit; k++)
    {
        if (flags[k] == 1)
            count++;
    }
    writeln(count);
}
