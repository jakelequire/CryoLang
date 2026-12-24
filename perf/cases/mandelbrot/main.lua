local width, height, max_iterations = 1200, 1200, 300
local inside = 0
for y = 0, height - 1 do
    local ci = y * 2.0 / height - 1.0
    for x = 0, width - 1 do
        local cr = x * 3.0 / width - 2.0
        local zr, zi = 0.0, 0.0
        local i = 0
        while i < max_iterations and zr * zr + zi * zi <= 4.0 do
            local t = zr * zr - zi * zi + cr
            zi = 2.0 * zr * zi + ci
            zr = t
            i = i + 1
        end
        if i == max_iterations then
            inside = inside + 1
        end
    end
end
print(string.format("%d", inside))
