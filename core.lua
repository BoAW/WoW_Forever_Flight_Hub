local _, ns = ...

-- Shown on the map button and the settings page when Flight Hub is the only one of Mini
-- Tweaker, Pet Map and Flight Hub: the game's flight master icon from minimap tracking.
ns.ICON = "Interface\\Minimap\\Tracking\\FlightMaster"

-- In combat the game blocks two calls an addon's map pins make when they are acquired
-- (SetPassThroughButtons and SetPropagateMouseClicks), which gives "Interface action failed
-- because of an AddOn". The addon's pins are therefore made when the fight is over.
local refreshAfterCombat = {}
local combatEvents = CreateFrame("Frame")
combatEvents:SetScript("OnEvent", function()
    combatEvents:UnregisterEvent("PLAYER_REGEN_ENABLED")
    for provider in pairs(refreshAfterCombat) do
        refreshAfterCombat[provider] = nil
        if provider:GetMap() then
            provider:RefreshAllData()
        end
    end
end)

-- True in combat, after the provider is set to be refreshed when the fight is over.
function ns.WaitForCombatEnd(provider)
    if not InCombatLockdown() then
        return false
    end
    refreshAfterCombat[provider] = true
    combatEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
    return true
end

-- Gives a box on the world map a light parchment look; text on it is dark.
function ns.StyleMapBox(box)
    box:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    box:SetBackdropColor(0.96, 0.93, 0.84, 0.92)
    box:SetBackdropBorderColor(0.45, 0.38, 0.25)
end

-- Lets a frame on the world map be moved with Shift and drag, kept inside the map. Its place
-- is kept in FlightHubDB[placeKey] as a share of the map's width and height, so it keeps
-- its place when the map changes size; with nothing kept, placeDefault puts it in its normal
-- place. handles are the frames it can be grabbed by. Returns the function that places it.
function ns.MakeMovableOnMap(frame, placeKey, placeDefault, handles)
    local container = WorldMapFrame.ScrollContainer

    local function Place()
        local place = FlightHubDB[placeKey]
        frame:ClearAllPoints()
        if place then
            frame:SetPoint("CENTER", container, "TOPLEFT", place.x * container:GetWidth(), -place.y * container:GetHeight())
        else
            placeDefault(frame, container)
        end
    end

    -- Follows the cursor while the frame is dragged.
    local dragDriver = CreateFrame("Frame")
    dragDriver:Hide()
    dragDriver:SetScript("OnUpdate", function()
        local left, top = container:GetLeft(), container:GetTop()
        local width, height = container:GetSize()
        if not (left and width > 0 and height > 0) then
            return
        end
        local scale = container:GetEffectiveScale()
        local cursorX, cursorY = GetCursorPosition()
        local halfWidth, halfHeight = frame:GetWidth() / 2, frame:GetHeight() / 2
        local x = math.min(math.max(cursorX / scale - left, halfWidth), width - halfWidth)
        local y = math.min(math.max(top - cursorY / scale, halfHeight), height - halfHeight)
        FlightHubDB[placeKey] = { x = x / width, y = y / height }
        Place()
    end)

    for _, handle in ipairs(handles) do
        handle:RegisterForDrag("LeftButton")
        handle:SetScript("OnDragStart", function()
            if IsShiftKeyDown() then
                GameTooltip:Hide()
                dragDriver:Show()
            end
        end)
        handle:SetScript("OnDragStop", function()
            dragDriver:Hide()
        end)
    end
    -- The map's size changes when it is made larger or smaller.
    container:HookScript("OnSizeChanged", Place)
    Place()
    return Place
end

-- Shortens a line to the part inside the map (0 to 1 both ways), or returns nothing when
-- none of it is inside.
function ns.ClipToMap(x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    local first, last = 0, 1
    local function Clip(p, q)
        if p == 0 then
            return q >= 0
        end
        local t = q / p
        if p < 0 then
            if t > last then
                return false
            end
            first = math.max(first, t)
        else
            if t < first then
                return false
            end
            last = math.min(last, t)
        end
        return true
    end
    if Clip(-dx, x1) and Clip(dx, 1 - x1) and Clip(-dy, y1) and Clip(dy, 1 - y1) then
        return x1 + first * dx, y1 + first * dy, x1 + last * dx, y1 + last * dy
    end
end

-- The player's map and world position: mapID, continentID, x, y; or nil.
function ns.PlayerPosition()
    local mapID = C_Map.GetBestMapForUnit("player")
    local position = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    if not position then
        return nil
    end
    local continentID, x, y = ns.MapToWorld(mapID, position:GetXY())
    if not continentID then
        return nil
    end
    return mapID, continentID, x, y
end

-- Unit steps in world yards towards east and south on each map, as world and map axes are
-- not the same.
local mapAxes = {}

-- A step in world yards as yards towards east and south on a map, or nil.
function ns.EastSouth(mapID, dx, dy)
    local axes = mapAxes[mapID]
    if not axes then
        local _, x0, y0 = ns.MapToWorld(mapID, 0, 0)
        local _, x1, y1 = ns.MapToWorld(mapID, 1, 0)
        local _, x2, y2 = ns.MapToWorld(mapID, 0, 1)
        if not (x0 and x1 and x2) then
            return nil
        end
        local eastLength = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
        local southLength = math.sqrt((x2 - x0) ^ 2 + (y2 - y0) ^ 2)
        if eastLength == 0 or southLength == 0 then
            return nil
        end
        axes = {
            (x1 - x0) / eastLength, (y1 - y0) / eastLength,
            (x2 - x0) / southLength, (y2 - y0) / southLength,
        }
        mapAxes[mapID] = axes
    end
    return dx * axes[1] + dy * axes[2], dx * axes[3] + dy * axes[4]
end
