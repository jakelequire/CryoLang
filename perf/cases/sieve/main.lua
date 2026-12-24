local ffi = require("ffi")

local limit = 50000000
local flags = ffi.new("uint8_t[?]", limit + 1)
ffi.fill(flags, limit + 1, 1)
flags[0] = 0
flags[1] = 0
local i = 2
while i * i <= limit do
    if flags[i] == 1 then
        for j = i * i, limit, i do
            flags[j] = 0
        end
    end
    i = i + 1
end
local count = 0
for k = 0, limit do
    if flags[k] == 1 then
        count = count + 1
    end
end
print(string.format("%d", count))
