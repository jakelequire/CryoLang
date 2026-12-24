local operations, key_space = 5000000, 1000000
local counts = {}
local distinct = 0
local seed = 42
for _ = 1, operations do
    seed = seed * 48271 % 2147483647
    local key = seed % key_space
    local current = counts[key]
    if current then
        counts[key] = current + 1
    else
        counts[key] = 1
        distinct = distinct + 1
    end
end
local checksum = 0
for k = 0, key_space - 1 do
    local value = counts[k]
    if value then
        checksum = checksum + value * k
    end
end
print(string.format("%d %d", distinct, checksum))
