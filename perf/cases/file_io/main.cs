using System;
using System.IO;
using System.Text;

const long lines = 2000000;
long total = 0;
for (long round = 0; round < 3; round++)
{
    StringBuilder text = new StringBuilder();
    for (long i = 0; i < lines; i++)
    {
        text.Append("line ").Append(i + round).Append('\n');
    }
    File.WriteAllText("bench_io.txt", text.ToString());
    string content = File.ReadAllText("bench_io.txt");
    foreach (ReadOnlySpan<char> line in content.AsSpan().EnumerateLines())
    {
        if (line.Length > 0)
        {
            total += long.Parse(line.Slice(5));
        }
    }
}
File.Delete("bench_io.txt");
Console.WriteLine(total);
