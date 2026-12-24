local lines = 2000000
local total = 0
for round = 0, 2 do
    local pieces = {}
    for i = 0, lines - 1 do
        pieces[#pieces + 1] = "line " .. (i + round) .. "\n"
    end
    local out = assert(io.open("bench_io.txt", "wb"))
    assert(out:write(table.concat(pieces)))
    out:close()
    local file = assert(io.open("bench_io.txt", "rb"))
    local content = file:read("*a")
    file:close()
    for line in content:gmatch("[^\n]+") do
        total = total + tonumber(line:sub(6))
    end
end
os.remove("bench_io.txt")
print(string.format("%d", total))
