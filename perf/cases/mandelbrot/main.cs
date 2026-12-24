using System;

const long width = 1200, height = 1200, maxIterations = 300;
long inside = 0;
for (long y = 0; y < height; y++)
{
    double ci = (double)y * 2.0 / (double)height - 1.0;
    for (long x = 0; x < width; x++)
    {
        double cr = (double)x * 3.0 / (double)width - 2.0;
        double zr = 0.0, zi = 0.0;
        long i = 0;
        while (i < maxIterations && zr * zr + zi * zi <= 4.0)
        {
            double t = zr * zr - zi * zi + cr;
            zi = 2.0 * zr * zi + ci;
            zr = t;
            i++;
        }
        if (i == maxIterations)
        {
            inside++;
        }
    }
}
Console.WriteLine(inside);
