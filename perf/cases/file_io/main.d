import std.array : appender;
import std.conv : to, toChars;
import std.file : readText, remove, write;
import std.stdio : writeln;
import std.string : lineSplitter;

void main()
{
    const long lines = 2_000_000;
    long total = 0;
    for (long round = 0; round < 3; round++)
    {
        auto text = appender!string;
        for (long i = 0; i < lines; i++)
        {
            text.put("line ");
            text.put(toChars(i + round));
            text.put('\n');
        }
        write("bench_io.txt", text[]);
        const content = readText("bench_io.txt");
        foreach (line; content.lineSplitter)
            total += line[5 .. $].to!long;
    }
    remove("bench_io.txt");
    writeln(total);
}
