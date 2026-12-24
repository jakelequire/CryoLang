#include <charconv>
#include <cstdint>
#include <iostream>
#include <string>
#include <string_view>

int main() {
    const std::int64_t count = 5000000;
    std::string text;
    for (std::int64_t i = 0; i < count; i++) {
        if (i > 0) {
            text.push_back(',');
        }
        text += std::to_string(i);
    }
    std::int64_t sum = 0, parts = 0;
    std::string_view rest = text;
    for (;;) {
        std::size_t comma = rest.find(',');
        std::string_view part = rest.substr(0, comma);
        std::int64_t value = 0;
        auto result = std::from_chars(part.data(), part.data() + part.size(), value);
        if (result.ec != std::errc()) {
            return 1;
        }
        sum += value;
        parts++;
        if (comma == std::string_view::npos) {
            break;
        }
        rest.remove_prefix(comma + 1);
    }
    std::cout << text.size() << " " << parts << " " << sum << "\n";
}
