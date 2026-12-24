local count = 5000000
local pieces = {}
for i = 0, count - 1 do
    pieces[#pieces + 1] = tostring(i)
end
local text = table.concat(pieces, ",")
local sum, parts = 0, 0
for part in text:gmatch("[^,]+") do
    sum = sum + tonumber(part)
    parts = parts + 1
end
print(string.format("%d %d %d", #text, parts, sum))
