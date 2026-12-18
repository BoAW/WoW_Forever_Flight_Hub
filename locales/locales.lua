local _, ns = ...

-- Texts are looked up by their English wording. The file for the game's language fills in the
-- translations; a text without one is shown in English.
ns.L = setmetatable({}, {
    __index = function(_, key)
        return key
    end,
})
