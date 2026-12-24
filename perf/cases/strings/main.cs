using System;
using System.Text;

const long count = 5000000;
StringBuilder builder = new StringBuilder();
for (long i = 0; i < count; i++)
{
    if (i > 0)
    {
        builder.Append(',');
    }
    builder.Append(i);
}
string text = builder.ToString();
long sum = 0, parts = 0;
foreach (string part in text.Split(','))
{
    sum += long.Parse(part);
    parts++;
}
Console.WriteLine($"{text.Length} {parts} {sum}");
