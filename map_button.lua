-- The round button on the world map that Mini Tweaker, Pet Map and Flight Hub share. This
-- same file is in each of them, and the newest version of it that is loaded is used.
--
-- With one of the addons installed, the button shows that addon's icon and its menu opens the
-- addon's choices directly. With two or more, it shows the Mini Tweaker icon and the menu has
-- one submenu per addon. The button can be moved on the map with Shift and drag; its place is
-- kept in each addon's own saved data, so it stays put whichever of them are installed.
--
-- An addon registers with ForeverMapButton:Register(addon), where addon has:
--   name        the addon's name, the title of its submenu
--   order       where its submenu comes in the menu, lowest first
--   icon        the icon shown when it is the only addon
--   buildMenu   function(root) that adds the addon's choices to a menu
--   addTooltip  function(tooltip) that adds the addon's lines to the button's tooltip
--   isActive    optional function: the icon is grey when it returns false (only addon)
--   getPlace    function() that returns the kept place, or nil
--   setPlace    function(place) that keeps a place, or forgets it when place is nil

local _, ns = ...
local L = ns.L

-- 2: the button's texts follow the game's language.
local VERSION = 2

local lib = _G.ForeverMapButton
if lib and lib.version >= VERSION then
    return
end
lib = lib or { addons = {} }
lib.version = VERSION
_G.ForeverMapButton = lib

-- The icon when more than one of the addons is installed: Mini Tweaker's.
local SHARED_ICON = "Interface\\Icons\\INV_Misc_Wrench_01"
local START_OFFSET_X, START_OFFSET_Y = -4, -4

local function SortedAddons()
    local list = {}
    for _, addon in pairs(lib.addons) do
        table.insert(list, addon)
    end
    table.sort(list, function(a, b)
        return a.order < b.order
    end)
    return list
end

-- A round button like the game's minimap buttons: icon, dark background and ring.
local function CreateRoundButton(parent)
    local button = CreateFrame("Button", "ForeverMapButtonFrame", parent)
    button:SetSize(31, 31)
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetSize(20, 20)
    background:SetPoint("TOPLEFT", 7, -5)

    button.Icon = button:CreateTexture(nil, "ARTWORK")
    button.Icon:SetSize(17, 17)
    button.Icon:SetPoint("TOPLEFT", 7, -6)
    button.Icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    return button
end

local function GetPlace()
    for _, addon in ipairs(SortedAddons()) do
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

-- Puts the button where it was kept, as a share of the map's width and height so it keeps
-- its place when the map changes size, or in the top right corner.
function lib.Place()
    local button = lib.button
    if not button then
        return
    end
    local container = WorldMapFrame.ScrollContainer
    local place = GetPlace()
    button:ClearAllPoints()
    if place then
        button:SetPoint("CENTER", container, "TOPLEFT", place.x * container:GetWidth(), -place.y * container:GetHeight())
    else
        button:SetPoint("TOPRIGHT", container, "TOPRIGHT", START_OFFSET_X, START_OFFSET_Y)
    end
end

-- Puts the button back in the top right corner.
function lib.ResetPlace()
    SetPlace(nil)
    lib.Place()
end

-- The icon follows which addons are installed.
function lib.Update()
    local button = lib.button
    if not button then
        return
    end
    local addons = SortedAddons()
    if #addons == 1 then
        local addon = addons[1]
        button.Icon:SetTexture(addon.icon)
        button.Icon:SetDesaturated(addon.isActive ~= nil and not addon.isActive())
    else
        button.Icon:SetTexture(SHARED_ICON)
        button.Icon:SetDesaturated(false)
    end
end

local function ShowTooltip(self)
    local addons = SortedAddons()
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if #addons == 1 then
        addons[1].addTooltip(GameTooltip)
    else
        local names = {}
        for _, addon in ipairs(addons) do
            table.insert(names, addon.name)
        end
        GameTooltip:AddLine(table.concat(names, ", "))
        GameTooltip:AddLine(L["Click to choose what the map shows."], 1, 1, 1)
    end
    GameTooltip:AddLine(L["Shift and drag to move the button."], 1, 1, 1)
    GameTooltip:Show()
end

local function OpenMenu(self)
    GameTooltip:Hide()
    local addons = SortedAddons()
    MenuUtil.CreateContextMenu(self, function(_, root)
        if #addons == 1 then
            addons[1].buildMenu(root)
            return
        end
        for _, addon in ipairs(addons) do
            addon.buildMenu(root:CreateButton(addon.name))
        end
    end)
end

-- Follows the cursor while the button is dragged, kept inside the map.
local function CreateDragDriver(button)
    local container = WorldMapFrame.ScrollContainer
    local driver = CreateFrame("Frame")
    driver:Hide()
    driver:SetScript("OnUpdate", function()
        local left, top = container:GetLeft(), container:GetTop()
        local width, height = container:GetSize()
        if not (left and width > 0 and height > 0) then
            return
        end
        local scale = container:GetEffectiveScale()
        local cursorX, cursorY = GetCursorPosition()
        local halfWidth, halfHeight = button:GetWidth() / 2, button:GetHeight() / 2
        local x = math.min(math.max(cursorX / scale - left, halfWidth), width - halfWidth)
        local y = math.min(math.max(top - cursorY / scale, halfHeight), height - halfHeight)
        SetPlace({ x = x / width, y = y / height })
        lib.Place()
    end)
    return driver
end

local function CreateButton()
    local container = WorldMapFrame.ScrollContainer
    local button = CreateRoundButton(WorldMapFrame)
    -- Above the map's pins, which are drawn on the map's canvas.
    button:SetFrameLevel(container:GetFrameLevel() + 1000)
    button:RegisterForClicks("LeftButtonUp")
    button:SetScript("OnClick", OpenMenu)
    button:SetScript("OnEnter", ShowTooltip)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local dragDriver = CreateDragDriver(button)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnDragStart", function()
        if IsShiftKeyDown() then
            GameTooltip:Hide()
            dragDriver:Show()
        end
    end)
    button:SetScript("OnDragStop", function()
        dragDriver:Hide()
    end)
    -- The map's size changes when it is made larger or smaller.
    container:HookScript("OnSizeChanged", lib.Place)
    lib.button = button
end

-- Adds an addon to the button; the button is made when the first addon registers.
function lib:Register(addon)
    lib.addons[addon.name] = addon
    local function Setup()
        if not lib.button then
            CreateButton()
        end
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
