local _, ns = ...

-- Texts by group and name, L.Group.Name, as in enUS.lua. enUS.lua adds the English texts first and
-- the file for the game's language then replaces the ones it translates, so a text without a
-- translation stays in English. A name no file has shows itself, so it is easy to spot.
ns.L = {}

local function ShowName(_, key)
    return key
end

function ns.AddTexts(texts)
    for group, names in pairs(texts) do
        ns.L[group] = ns.L[group] or setmetatable({}, { __index = ShowName })
        for name, text in pairs(names) do
            ns.L[group][name] = text
        end
    end
end
