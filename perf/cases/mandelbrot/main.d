import std.stdio;

void main()
{
    const long width = 1200, height = 1200, maxIterations = 300;
    long inside = 0;
    for (long y = 0; y < height; y++)
    {
        const double ci = cast(double) y * 2.0 / cast(double) height - 1.0;
        for (long x = 0; x < width; x++)
        {
            const double cr = cast(double) x * 3.0 / cast(double) width - 2.0;
            double zr = 0.0, zi = 0.0;
            long i = 0;
            while (i < maxIterations && zr * zr + zi * zi <= 4.0)
            {
                const double t = zr * zr - zi * zi + cr;
                zi = 2.0 * zr * zi + ci;
                zr = t;
                i++;
            }
            if (i == maxIterations)
                inside++;
        }
    }
    writeln(inside);
}
