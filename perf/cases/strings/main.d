import std.algorithm : splitter;
import std.array : appender;
import std.conv : to, toChars;
import std.stdio;

void main()
{
    const long count = 5_000_000;
    auto text = appender!string;
    for (long i = 0; i < count; i++)
    {
        if (i > 0)
            text.put(',');
        text.put(toChars(i));
    }
    long sum = 0, parts = 0;
    foreach (part; text[].splitter(','))
    {
        sum += part.to!long;
        parts++;
    }
    writeln(text[].length, " ", parts, " ", sum);
}
