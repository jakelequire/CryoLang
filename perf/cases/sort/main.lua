local count = 8000000
local values = {}
local seed = 42
for i = 1, count do
    seed = seed * 48271 % 2147483647
    values[i] = seed
end
table.sort(values)
local checksum = 0
for k = 1, count, 1000 do
    checksum = checksum + values[k]
end
print(string.format("%d %d %d", values[1], values[count], checksum))
