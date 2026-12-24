#include <cstdint>
#include <iostream>
#include <unordered_map>

int main() {
    const std::int64_t operations = 5000000, key_space = 1000000;
    std::unordered_map<std::int64_t, std::int64_t> counts;
    std::int64_t seed = 42;
    for (std::int64_t i = 0; i < operations; i++) {
        seed = seed * 48271 % 2147483647;
        counts[seed % key_space] += 1;
    }
    std::int64_t checksum = 0;
    for (std::int64_t k = 0; k < key_space; k++) {
        auto found = counts.find(k);
        if (found != counts.end()) {
            checksum += found->second * k;
        }
    }
    std::cout << counts.size() << " " << checksum << "\n";
}
