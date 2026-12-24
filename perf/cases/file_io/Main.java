import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

public class Main {
    public static void main(String[] args) throws IOException {
        long lines = 2000000;
        long total = 0;
        Path path = Path.of("bench_io.txt");
        for (long round = 0; round < 3; round++) {
            StringBuilder text = new StringBuilder();
            for (long i = 0; i < lines; i++) {
                text.append("line ");
                text.append(i + round);
                text.append('\n');
            }
            Files.writeString(path, text, StandardCharsets.UTF_8);
            String content = Files.readString(path, StandardCharsets.UTF_8);
            for (String line : content.split("\n")) {
                total += Long.parseLong(line.substring(5));
            }
        }
        Files.delete(path);
        System.out.println(total);
    }
}
