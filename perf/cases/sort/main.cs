using System;
using System.Collections.Generic;

const int count = 8000000;
List<long> values = new List<long>(count);
long seed = 42;
for (int i = 0; i < count; i++)
{
    seed = seed * 48271 % 2147483647;
    values.Add(seed);
}
values.Sort();
long checksum = 0;
for (int k = 0; k < count; k += 1000)
{
    checksum += values[k];
}
Console.WriteLine($"{values[0]} {values[count - 1]} {checksum}");
