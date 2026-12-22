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

-- The layers frames are drawn in, lowest first. The box is put one layer above the map, and at
-- least in FULLSCREEN, so neither the map's own frame and border nor the windows beside the map
-- (such as Mini Tweaker's Vendors window, in HIGH and DIALOG) cover it.
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local LOWEST_BOX_STRATA = 6 -- FULLSCREEN

local function RaiseAboveMap(frame)
    local mapStrata = WorldMapFrame:GetFrameStrata()
    for i, strata in ipairs(STRATA) do
        if strata == mapStrata then
            -- The game sets the map's layer on all its frames when the map is shown or changes
            -- size, so the layer is fixed; it is loosened only while it is set here.
            local fixable = frame.SetFixedFrameStrata ~= nil
            if fixable then
                frame:SetFixedFrameStrata(false)
            end
            frame:SetFrameStrata(STRATA[math.min(math.max(i + 1, LOWEST_BOX_STRATA), #STRATA - 1)])
            if fixable then
                frame:SetFixedFrameStrata(true)
            end
            return
        end
    end
end

-- Lets a frame on the world map be moved with Shift and drag, anywhere on the screen, also
-- beside the map. Its place is kept in FlightHubDB[placeKey] as the centre of the frame, a share
-- of the screen's width and height from the bottom left (sx, sy); a place kept before that is a
-- share of the map from the top left (x, y). With nothing kept, placeDefault puts it in its
-- normal place. handles are the frames it can be grabbed by. Returns the function that places it.
function ns.MakeMovableOnMap(frame, placeKey, placeDefault, handles)
    local container = WorldMapFrame.ScrollContainer

    -- The screen's width and height in the frame's own units, which differ from the screen's
    -- when the map has another scale.
    local function ScreenSize()
        local ratio = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
        return UIParent:GetWidth() * ratio, UIParent:GetHeight() * ratio
    end

    -- Keeps a centre inside 0 to size, so the whole frame (half on each side) is inside.
    local function Clamp(value, half, size)
        return math.min(math.max(value, half), math.max(size - half, half))
    end

    -- A frame moved while folded up grows around its centre when folded out, so it is pushed back
    -- inside here; the kept place is not changed, so it is back there when folded up again.
    local function Place()
        local place = FlightHubDB[placeKey]
        -- The map's layer and scale can change when it is made larger or smaller.
        RaiseAboveMap(frame)
        frame:SetScale(WorldMapFrame:GetEffectiveScale() / UIParent:GetEffectiveScale())
        local halfWidth, halfHeight = frame:GetWidth() / 2, frame:GetHeight() / 2
        frame:ClearAllPoints()
        if place and place.sx then
            local width, height = ScreenSize()
            frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT",
                Clamp(place.sx * width, halfWidth, width), Clamp(place.sy * height, halfHeight, height))
        elseif place then
            local width, height = container:GetSize()
            frame:SetPoint("CENTER", container, "TOPLEFT",
                Clamp(place.x * width, halfWidth, width), -Clamp(place.y * height, halfHeight, height))
        else
            placeDefault(frame, container)
        end
    end

    -- Follows the cursor while the frame is dragged.
    local dragDriver = CreateFrame("Frame")
    dragDriver:Hide()
    dragDriver:SetScript("OnUpdate", function()
        local width, height = ScreenSize()
        if not (width > 0 and height > 0) then
            return
        end
        local scale = frame:GetEffectiveScale()
        local cursorX, cursorY = GetCursorPosition()
        local x = Clamp(cursorX / scale, frame:GetWidth() / 2, width)
        local y = Clamp(cursorY / scale, frame:GetHeight() / 2, height)
        FlightHubDB[placeKey] = { sx = x / width, sy = y / height }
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
    -- The map's size changes when it is made larger or smaller, and the screen's size in the
    -- interface's units with the UI scale.
    container:HookScript("OnSizeChanged", Place)
    UIParent:HookScript("OnSizeChanged", Place)
    -- The map's layer may have changed while it was hidden.
    WorldMapFrame:HookScript("OnShow", Place)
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
