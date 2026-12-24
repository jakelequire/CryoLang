#include <cstdint>
#include <iostream>
#include <vector>

int main() {
    const std::size_t limit = 50000000;
    std::vector<std::uint8_t> flags(limit + 1, 1);
    flags[0] = 0;
    flags[1] = 0;
    for (std::size_t i = 2; i * i <= limit; i++) {
        if (flags[i] == 1) {
            for (std::size_t j = i * i; j <= limit; j += i) {
                flags[j] = 0;
            }
        }
    }
    std::int64_t count = 0;
    for (std::size_t k = 0; k <= limit; k++) {
        if (flags[k] == 1) {
            count++;
        }
    }
    std::cout << count << "\n";
}
