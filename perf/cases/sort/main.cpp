#include <algorithm>
#include <cstdint>
#include <iostream>
#include <vector>

int main() {
    const std::size_t count = 8000000;
    std::vector<std::int64_t> values;
    values.reserve(count);
    std::int64_t seed = 42;
    for (std::size_t i = 0; i < count; i++) {
        seed = seed * 48271 % 2147483647;
        values.push_back(seed);
    }
    std::sort(values.begin(), values.end());
    std::int64_t checksum = 0;
    for (std::size_t k = 0; k < count; k += 1000) {
        checksum += values[k];
    }
    std::cout << values[0] << " " << values[count - 1] << " " << checksum << "\n";
}
