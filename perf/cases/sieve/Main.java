import java.util.Arrays;

public class Main {
    public static void main(String[] args) {
        int limit = 50000000;
        byte[] flags = new byte[limit + 1];
        Arrays.fill(flags, (byte) 1);
        flags[0] = 0;
        flags[1] = 0;
        for (long i = 2; i * i <= limit; i++) {
            if (flags[(int) i] == 1) {
                for (long j = i * i; j <= limit; j += i) {
                    flags[(int) j] = 0;
                }
            }
        }
        long count = 0;
        for (int k = 0; k <= limit; k++) {
            if (flags[k] == 1) {
                count++;
            }
        }
        System.out.println(count);
    }
}
