import java.util.Arrays;

public class Main {
    public static void main(String[] args) {
        int count = 8000000;
        long[] values = new long[count];
        long seed = 42;
        for (int i = 0; i < count; i++) {
            seed = seed * 48271 % 2147483647;
            values[i] = seed;
        }
        Arrays.sort(values);
        long checksum = 0;
        for (int k = 0; k < count; k += 1000) {
            checksum += values[k];
        }
        System.out.println(values[0] + " " + values[count - 1] + " " + checksum);
    }
}
