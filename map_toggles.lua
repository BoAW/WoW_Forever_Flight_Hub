-- The small box of checkboxes on the world map that Mini Tweaker and Flight Hub share, such as
-- Routes and Nearest flight path. This same file is in each of them, and the newest version
-- of it that is loaded is used. The box shows every checkbox of the addons installed, on the
-- world, continent and zone maps. It starts in the bottom left corner of the map and can be
-- moved with Shift and drag, anywhere on the screen, also beside the map; its place is kept in
-- each addon's own saved data. The button in its top right corner folds it up to a narrow
-- title line and out again, so it is not in the way.
--
-- An addon registers with ForeverMapToggles:Register(addon), where addon has:
--   name      the addon's name
--   toggles   list of checkboxes: { label, order, tooltip, get = function() -> boolean,
--             set = function(value) }; order puts them below one another, lowest first
--   getPlace  function() that returns the kept place, or nil
--   setPlace  function(place) that keeps a place, or forgets it when place is nil
--   getCollapsed, setCollapsed (optional) keep whether the box is folded up
--   onSizeChanged (optional) function() called when the box is folded up or out
-- An addon calls ForeverMapToggles.Update() when one of its values changes elsewhere.

local _, ns = ...
local L = ns.L

-- 3: the box's texts follow the game's language.
-- 4: the box stays inside the map when it is folded out near an edge.
-- 5: the box can be moved anywhere on the screen, also beside the map.
-- 6: lower rows with smaller checkboxes and text, so the box takes less room.
-- 7: the box is drawn above the map's frame and border.
-- 8: the box is drawn above the windows beside the map too.
-- 9: the box's layer is fixed, so the map does not set it back to its own.
-- 10: the box is no longer a part of the map, so the map cannot set its layer; it is shown
--     and hidden with the map, at the map's scale.
local VERSION = 10

local lib = _G.ForeverMapToggles
if lib and lib.version >= VERSION then
    return
end
lib = lib or { addons = {} }
lib.version = VERSION
_G.ForeverMapToggles = lib

local ROW_HEIGHT = 18
-- The checkbox texts, a size smaller than GameFontNormalSmall.
local LABEL_FONT_SIZE = 9
local PADDING = 4
local FOLD_BUTTON_SIZE = 16
local TITLE = L.MapToggles.MapOptions

local SHOWN_MAP_TYPES = {
    [Enum.UIMapType.World] = true,
    [Enum.UIMapType.Continent] = true,
    [Enum.UIMapType.Zone] = true,
}

local function SortedToggles()
    local list = {}
    for _, addon in pairs(lib.addons) do
        for _, toggle in ipairs(addon.toggles) do
            table.insert(list, toggle)
        end
    end
    table.sort(list, function(a, b)
        return a.order < b.order
    end)
    return list
end

local function GetPlace()
    for _, addon in pairs(lib.addons) do
        local place = addon.getPlace()
        if place then
            return place
        end
    end
end

local function SetPlace(place)
    for _, addon in pairs(lib.addons) do
        addon.setPlace(place)
    end
end

local function IsCollapsed()
    for _, addon in pairs(lib.addons) do
        if addon.getCollapsed and addon.getCollapsed() then
            return true
        end
    end
    return false
end

local function SetCollapsed(collapsed)
    for _, addon in pairs(lib.addons) do
        if addon.setCollapsed then
            addon.setCollapsed(collapsed)
        end
    end
end

-- Shows the checkboxes, or only the title line when the box is folded up, and sizes the box.
local function Layout()
    local box = lib.box
    local collapsed = IsCollapsed()
    for _, row in ipairs(box.rows) do
        row.check:SetShown(not collapsed)
        row.label:SetShown(not collapsed)
    end
    box.title:SetShown(collapsed)
    local sign = collapsed and "Plus" or "Minus"
    box.fold:SetNormalTexture("Interface\\Buttons\\UI-" .. sign .. "Button-Up")
    box.fold:SetPushedTexture("Interface\\Buttons\\UI-" .. sign .. "Button-Down")
    if collapsed then
        box:SetSize(9 + box.title:GetStringWidth() + 6 + FOLD_BUTTON_SIZE + 6, FOLD_BUTTON_SIZE + 12)
    else
        box:SetSize(box.fullWidth, box.fullHeight)
    end
    lib.Place()
    for _, addon in pairs(lib.addons) do
        if addon.onSizeChanged then
            addon.onSizeChanged()
        end
    end
end

-- The layers frames are drawn in, lowest first. The box is put one layer above the map, and at
-- least in FULLSCREEN, so neither the map's own frame and border nor the windows beside the map
-- (such as Mini Tweaker's Vendors window, in HIGH and DIALOG) cover it.
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local LOWEST_BOX_STRATA = 6 -- FULLSCREEN

local function RaiseAboveMap(box)
    local mapStrata = WorldMapFrame:GetFrameStrata()
    for i, strata in ipairs(STRATA) do
        if strata == mapStrata then
            -- The game sets the map's layer on all its frames when the map is shown or changes
            -- size, so the layer is fixed; it is loosened only while it is set here.
            local fixable = box.SetFixedFrameStrata ~= nil
            if fixable then
                box:SetFixedFrameStrata(false)
            end
            box:SetFrameStrata(STRATA[math.min(math.max(i + 1, LOWEST_BOX_STRATA), #STRATA - 1)])
            if fixable then
                box:SetFixedFrameStrata(true)
            end
            return
        end
    end
end

-- The screen's width and height in the box's own units, which differ from the screen's
-- when the map has another scale.
local function ScreenSize(box)
    local ratio = UIParent:GetEffectiveScale() / box:GetEffectiveScale()
    return UIParent:GetWidth() * ratio, UIParent:GetHeight() * ratio
end

-- Keeps a centre inside 0 to size, so the whole box (half on each side) is inside.
local function Clamp(value, half, size)
    return math.min(math.max(value, half), math.max(size - half, half))
end

-- Puts the box where it was kept, or in the bottom left corner of the map. A place kept since
-- version 5 is the centre of the box as a share of the screen (sx, sy, from the bottom left),
-- so the box can stand beside the map; an older one is a share of the map (x, y, from the top
-- left). A box moved while folded up grows around its centre when folded out, so it is pushed
-- back inside here; the kept place is not changed, so it is back there when folded up again.
function lib.Place()
    local box = lib.box
    if not box then
        return
    end
    local container = WorldMapFrame.ScrollContainer
    local place = GetPlace()
    -- The map's layer and scale can change when it is made larger or smaller.
    RaiseAboveMap(box)
    box:SetScale(WorldMapFrame:GetEffectiveScale() / UIParent:GetEffectiveScale())
    local halfWidth, halfHeight = box:GetWidth() / 2, box:GetHeight() / 2
    box:ClearAllPoints()
    if place and place.sx then
        local width, height = ScreenSize(box)
        box:SetPoint("CENTER", UIParent, "BOTTOMLEFT",
            Clamp(place.sx * width, halfWidth, width), Clamp(place.sy * height, halfHeight, height))
    elseif place then
        local width, height = container:GetSize()
        box:SetPoint("CENTER", container, "TOPLEFT",
            Clamp(place.x * width, halfWidth, width), -Clamp(place.y * height, halfHeight, height))
    else
        box:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 8, 8)
    end
end

-- Puts the box back in the bottom left corner.
function lib.ResetPlace()
    SetPlace(nil)
    lib.Place()
end

-- The height of the box, so other things in the bottom left corner can start above it.
function lib.GetHeight()
    return lib.box and lib.box:GetHeight() or 0
end

-- Shows the box on the kinds of map it is for, with each checkbox ticked as its value is.
function lib.Update()
    local box = lib.box
    if not box then
        return
    end
    local mapID = WorldMapFrame:GetMapID()
    local mapInfo = mapID and C_Map.GetMapInfo(mapID)
    box:SetShown(WorldMapFrame:IsShown() and mapInfo and SHOWN_MAP_TYPES[mapInfo.mapType] and #box.rows > 0 or false)
    for _, row in ipairs(box.rows) do
        row.check:SetChecked(row.toggle.get() and true or false)
    end
end

local function ShowTooltip(toggle)
    GameTooltip:SetOwner(lib.box, "ANCHOR_RIGHT")
    GameTooltip:AddLine(toggle.label)
    GameTooltip:AddLine(toggle.tooltip, 1, 1, 1, true)
    GameTooltip:AddLine(L.MapToggles.ShiftAndDragToMove, 1, 1, 1)
    GameTooltip:Show()
end

local function HideTooltip()
    GameTooltip:Hide()
end

-- Follows the cursor while the box is dragged, anywhere on the screen, also beside the map.
local function CreateDragDriver(box)
    local driver = CreateFrame("Frame")
    driver:Hide()
    driver:SetScript("OnUpdate", function()
        local width, height = ScreenSize(box)
        if not (width > 0 and height > 0) then
            return
        end
        local scale = box:GetEffectiveScale()
        local cursorX, cursorY = GetCursorPosition()
        local x = Clamp(cursorX / scale, box:GetWidth() / 2, width)
        local y = Clamp(cursorY / scale, box:GetHeight() / 2, height)
        SetPlace({ sx = x / width, sy = y / height })
        lib.Place()
    end)
    return driver
end

local function MakeDraggable(frame)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function()
        if IsShiftKeyDown() then
            GameTooltip:Hide()
            lib.dragDriver:Show()
        end
    end)
    frame:SetScript("OnDragStop", function()
        lib.dragDriver:Hide()
    end)
end

local function CreateBox()
    local container = WorldMapFrame.ScrollContainer
    local box = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    box:SetFrameLevel(container:GetFrameLevel() + 1000)
    box:EnableMouse(true)
    -- Light, like parchment, with dark text.
    box:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    box:SetBackdropColor(0.96, 0.93, 0.84, 0.92)
    box:SetBackdropBorderColor(0.45, 0.38, 0.25)
    box.rows = {}
    lib.box = box
    lib.dragDriver = CreateDragDriver(box)
    MakeDraggable(box)
    -- Between the checkboxes the box only says how to move it.
    box:SetScript("OnEnter", function()
        GameTooltip:SetOwner(box, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.MapToggles.ShiftAndDragToMove, 1, 1, 1)
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", HideTooltip)

    -- Shown only while the box is folded up.
    local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetTextColor(0.1, 0.1, 0.1)
    title:SetText(TITLE)
    title:SetPoint("LEFT", box, "LEFT", 9, 0)
    box.title = title

    local fold = CreateFrame("Button", nil, box)
    fold:SetSize(FOLD_BUTTON_SIZE, FOLD_BUTTON_SIZE)
    fold:SetPoint("TOPRIGHT", box, "TOPRIGHT", -6, -6)
    fold:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    fold:SetScript("OnClick", function()
        SetCollapsed(not IsCollapsed())
        Layout()
    end)
    fold:SetScript("OnEnter", function()
        GameTooltip:SetOwner(box, "ANCHOR_RIGHT")
        GameTooltip:AddLine(IsCollapsed() and L.Common.UnfoldBox or L.Common.FoldBoxUp)
        GameTooltip:Show()
    end)
    fold:SetScript("OnLeave", HideTooltip)
    box.fold = fold

    hooksecurefunc(WorldMapFrame, "OnMapChanged", lib.Update)
    WorldMapFrame:HookScript("OnShow", lib.Update)
    -- The map's layer may have changed while it was hidden.
    WorldMapFrame:HookScript("OnShow", lib.Place)
    WorldMapFrame:HookScript("OnHide", function()
        box:Hide()
    end)
    -- The map's size changes when it is made larger or smaller.
    container:HookScript("OnSizeChanged", lib.Place)
    -- The screen's size in the interface's units changes with the UI scale.
    UIParent:HookScript("OnSizeChanged", lib.Place)
end

-- Makes one row per checkbox, below one another, and sizes the box to fit them.
local function BuildRows()
    local box = lib.box
    for _, row in ipairs(box.rows) do
        row.check:Hide()
        row.label:Hide()
    end
    box.rows = {}

    local widest = 0
    for index, toggle in ipairs(SortedToggles()) do
        local check = CreateFrame("CheckButton", nil, box, "UICheckButtonTemplate")
        check:SetSize(ROW_HEIGHT, ROW_HEIGHT)
        check:SetPoint("TOPLEFT", box, "TOPLEFT", PADDING, -PADDING - (index - 1) * ROW_HEIGHT)
        local label = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        local font, _, flags = label:GetFont()
        label:SetFont(font, LABEL_FONT_SIZE, flags)
        label:SetTextColor(0.1, 0.1, 0.1)
        label:SetText(toggle.label)
        label:SetPoint("LEFT", check, "RIGHT", 0, 1)
        widest = math.max(widest, label:GetStringWidth())

        check:SetScript("OnClick", function(self)
            toggle.set(self:GetChecked() and true or false)
            lib.Update()
        end)
        check:SetScript("OnEnter", function()
            ShowTooltip(toggle)
        end)
        check:SetScript("OnLeave", HideTooltip)
        MakeDraggable(check)
        table.insert(box.rows, { toggle = toggle, check = check, label = label })
    end
    -- Room on the right of the first row for the fold button.
    box.fullWidth = PADDING + ROW_HEIGHT + widest + 10 + FOLD_BUTTON_SIZE + 4
    box.fullHeight = PADDING * 2 + #box.rows * ROW_HEIGHT + 2
    Layout()
end

-- Adds an addon's checkboxes to the box; the box is made when the first addon registers.
function lib:Register(addon)
    lib.addons[addon.name] = addon
    local function Setup()
        if not lib.box then
            CreateBox()
        end
        BuildRows()
        lib.Place()
        lib.Update()
    end
    -- The world map is loaded on demand in some game versions.
    if WorldMapFrame then
        Setup()
    else
        EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", Setup)
    end
end
