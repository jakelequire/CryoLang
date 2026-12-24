local function make(depth)
    if depth == 0 then
        return {}
    end
    return { left = make(depth - 1), right = make(depth - 1) }
end

local function check(node)
    local count = 1
    if node.left then
        count = count + check(node.left)
    end
    if node.right then
        count = count + check(node.right)
    end
    return count
end

local total = 0
for _ = 1, 100 do
    local tree = make(16)
    total = total + check(tree)
end
print(string.format("%d", total))
