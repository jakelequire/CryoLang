import java.util.HashMap;

public class Main {
    public static void main(String[] args) {
        long operations = 5000000;
        long keySpace = 1000000;
        HashMap<Long, Long> counts = new HashMap<>();
        long seed = 42;
        for (long i = 0; i < operations; i++) {
            seed = seed * 48271 % 2147483647;
            counts.merge(seed % keySpace, 1L, Long::sum);
        }
        long checksum = 0;
        for (long k = 0; k < keySpace; k++) {
            Long value = counts.get(k);
            if (value != null) {
                checksum += value * k;
            }
        }
        System.out.println(counts.size() + " " + checksum);
    }
}
