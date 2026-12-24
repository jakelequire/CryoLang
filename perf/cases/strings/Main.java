public class Main {
    public static void main(String[] args) {
        long count = 5000000;
        StringBuilder builder = new StringBuilder();
        for (long i = 0; i < count; i++) {
            if (i > 0) {
                builder.append(',');
            }
            builder.append(i);
        }
        String text = builder.toString();
        long sum = 0;
        long parts = 0;
        for (String part : text.split(",")) {
            sum += Long.parseLong(part);
            parts++;
        }
        System.out.println(text.length() + " " + parts + " " + sum);
    }
}
