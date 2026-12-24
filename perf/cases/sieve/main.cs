using System;

const int limit = 50000000;
byte[] flags = new byte[limit + 1];
Array.Fill(flags, (byte)1);
flags[0] = 0;
flags[1] = 0;
for (int i = 2; (long)i * i <= limit; i++)
{
    if (flags[i] == 1)
    {
        for (int j = i * i; j <= limit; j += i)
        {
            flags[j] = 0;
        }
    }
}
long count = 0;
for (int k = 0; k <= limit; k++)
{
    if (flags[k] == 1)
    {
        count++;
    }
}
Console.WriteLine(count);
