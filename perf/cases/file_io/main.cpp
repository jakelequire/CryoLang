#include <charconv>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <string>
#include <string_view>

int main() {
    const std::int64_t lines = 2000000;
    std::int64_t total = 0;
    for (std::int64_t round = 0; round < 3; round++) {
        std::string text;
        for (std::int64_t i = 0; i < lines; i++) {
            text += "line ";
            text += std::to_string(i + round);
            text.push_back('\n');
        }
        {
            std::ofstream file("bench_io.txt", std::ios::binary);
            file.write(text.data(), static_cast<std::streamsize>(text.size()));
            if (!file) {
                return 1;
            }
        }
        std::ifstream file("bench_io.txt", std::ios::binary | std::ios::ate);
        std::string content(static_cast<std::size_t>(file.tellg()), '\0');
        file.seekg(0);
        file.read(content.data(), static_cast<std::streamsize>(content.size()));
        if (!file) {
            return 1;
        }
        std::string_view rest = content;
        while (!rest.empty()) {
            std::size_t newline = rest.find('\n');
            std::string_view line = rest.substr(0, newline);
            std::int64_t value = 0;
            auto result = std::from_chars(line.data() + 5, line.data() + line.size(), value);
            if (result.ec != std::errc()) {
                return 1;
            }
            total += value;
            rest.remove_prefix(newline == std::string_view::npos ? rest.size() : newline + 1);
        }
    }
    std::remove("bench_io.txt");
    std::cout << total << "\n";
}
