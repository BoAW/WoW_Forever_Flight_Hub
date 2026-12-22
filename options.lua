local addonName, ns = ...
local L = ns.L

-- Shown at the top of the Flight Hub page itself.
local DESCRIPTION = L.Options.FlightHubShowsFlightPaths

-- How to draw the roads, shown under the description. Each English line fits on one line of the
-- page; in other languages the lines may wrap.
local DRAWING_ROADS = {
    L.Options.N1TypeFlighthubRoadDraw,
    L.Options.N2ClickAlongRoadOn,
    L.Options.N3ClickPointToJoin,
    L.Options.N4DragPointToMove,
    L.Options.N5EndRoadInBox,
    L.Options.N6ToJoinTwoZones,
    L.Options.N7HoldDownShiftAnd,
    L.Options.N8RoadsAreSavedWhen,
    L.Options.N9TypeFlighthubRoadRecord,
}

-- A changelog date, { day, month, year }, as "18 December 2026" in the game's language.
local function FormatDate(date)
    return date[1] .. " " .. L.Options.MonthNames[date[2]] .. " " .. date[3]
end

-- Shown at the bottom of the Flight Hub page, newest version first. Each line must fit on
-- one line of the page. CHANGELOG.md holds the same.
local CHANGELOG = {
    {
        version = "0.3.0",
        date = { 22, 12, 2026 },
        changes = L.Changelog.V0_3_0,
    },
    {
        version = "0.2.0",
        date = { 18, 12, 2026 },
        changes = L.Changelog.V0_2_0,
    },
    {
        version = "0.1.0",
        date = { 7, 12, 2026 },
        changes = L.Changelog.V0_1_0,
    },
}

-- The pages under Flight Hub in the settings list, in this order; the menu of the button on
-- the world map has the same parts.
local AREAS = { "ZoneMaps", "FollowingFlightPath", "Factions" }

-- Every option of the addon, in the order they are shown on its page and in the menu of the
-- button on the world map. The tooltip is also shown as text under the option.
local OPTIONS = {
    {
        key = "knownFlightPathsOnMap",
        area = "ZoneMaps",
        label = L.Options.ShowKnownFlightPaths,
        tooltip = L.Options.ShowKnownFlightPathsTooltip,
        default = true,
        apply = function()
            ns.UpdateFlightPaths()
        end,
    },
    {
        key = "undiscoveredFlightPathsOnMap",
        area = "ZoneMaps",
        label = L.Options.ShowUndiscoveredFlightPaths,
        tooltip = L.Options.ShowUndiscoveredFlightPathsTooltip,
        default = false,
        apply = function()
            ns.UpdateFlightPaths()
        end,
    },
    {
        key = "nearestFlightPathOnMap",
        area = "ZoneMaps",
        label = L.Options.WaysToNearestFlightPaths,
        tooltip = L.Options.WaysToNearestFlightPathsTooltip,
        default = false,
        apply = function(value)
            -- Following a flight path starts from these ways, so it stops with them.
            if not value and ns.StopFollowing then
                ns.StopFollowing()
            else
                ns.UpdateNearestFlightPath()
            end
        end,
    },
    {
        key = "followArrow",
        area = "FollowingFlightPath",
        label = L.Options.ArrowUnderMinimap,
        tooltip = L.Options.ArrowUnderMinimapTooltip,
        default = true,
        apply = function()
            ns.UpdateArrow()
        end,
    },
    {
        key = "followMinimapRoute",
        area = "FollowingFlightPath",
        label = L.Options.WayDrawnOnMinimap,
        tooltip = L.Options.WayDrawnOnMinimapTooltip,
        default = true,
        apply = function()
            ns.UpdateMinimapRoute()
        end,
    },
    {
        key = "allianceOnMap",
        area = "Factions",
        label = L.Options.AllianceFlightPaths,
        tooltip = L.Options.AllianceFlightPathsTooltip,
        default = true,
        apply = function()
            ns.UpdateFlightPaths()
        end,
    },
    {
        key = "hordeOnMap",
        area = "Factions",
        label = L.Options.HordeFlightPaths,
        tooltip = L.Options.HordeFlightPathsTooltip,
        default = true,
        apply = function()
            ns.UpdateFlightPaths()
        end,
    },
    {
        key = "bothFactionsOnMap",
        area = "Factions",
        label = L.Options.FlightPathsForBothFactions,
        tooltip = L.Options.FlightPathsForBothFactionsTooltip,
        default = true,
        apply = function()
            ns.UpdateFlightPaths()
        end,
    },
}


-- Saved data that Mini Tweaker kept before Flight Hub took over its flight paths.
local MOVED_FROM_MINI_TWEAKER = {
    "roads", "roadDrawingBoxPlace",
    "knownFlightPathsOnMap", "undiscoveredFlightPathsOnMap", "nearestFlightPathOnMap",
}
local COPIED_FROM_MINI_TWEAKER = { "allianceOnMap", "hordeOnMap", "bothFactionsOnMap" }

-- Once: takes over the roads and the choices from Mini Tweaker's saved data. The faction
-- choices are copied, as Mini Tweaker keeps its own for the boat routes.
local function TakeOverFromMiniTweaker()
    if FlightHubDB.tookOverFromMiniTweaker or type(MiniTweakerDB) ~= "table" then
        return
    end
    for _, key in ipairs(MOVED_FROM_MINI_TWEAKER) do
        if FlightHubDB[key] == nil then
            FlightHubDB[key] = MiniTweakerDB[key]
        end
        MiniTweakerDB[key] = nil
    end
    for _, key in ipairs(COPIED_FROM_MINI_TWEAKER) do
        if FlightHubDB[key] == nil then
            FlightHubDB[key] = MiniTweakerDB[key]
        end
    end
    FlightHubDB.tookOverFromMiniTweaker = true
end

-- Changes an option through its setting, so the settings page and the option's apply follow.
local function SetOption(key, value)
    local setting = Settings.GetSetting and Settings.GetSetting("FlightHub_" .. key)
    if setting then
        setting:SetValue(value)
    else
        FlightHubDB[key] = value
    end
end

local function AddCheckboxes(menu, area)
    for _, option in ipairs(OPTIONS) do
        if option.area == area then
            menu:CreateCheckbox(option.label, function()
                return FlightHubDB[option.key]
            end, function()
                SetOption(option.key, not FlightHubDB[option.key])
                -- Keeps the menu open, so several choices can be made in one go.
                return MenuResponse and MenuResponse.Refresh
            end)
        end
    end
end

local function IsAnythingShown()
    return FlightHubDB.knownFlightPathsOnMap or FlightHubDB.undiscoveredFlightPathsOnMap
        or FlightHubDB.nearestFlightPathOnMap
end

local function RegisterMapButton()
    ForeverMapButton:Register({
        name = "Flight Hub",
        order = 3,
        icon = ns.ICON,
        buildMenu = function(root)
            for index, area in ipairs(AREAS) do
                if index > 1 then
                    root:CreateDivider()
                end
                root:CreateTitle(L.Areas[area])
                AddCheckboxes(root, area)
            end
        end,
        addTooltip = function(tooltip)
            tooltip:AddLine("Flight Hub")
            tooltip:AddLine(L.Common.ClickToChooseWhatMap, 1, 1, 1)
        end,
        isActive = function()
            return IsAnythingShown() and true or false
        end,
        getPlace = function()
            return FlightHubDB.mapButtonPlace
        end,
        setPlace = function(place)
            FlightHubDB.mapButtonPlace = place
        end,
    })
end

-- Nearest flight paths in the box of checkboxes on the map, shared with Mini Tweaker.
local function RegisterMapToggles()
    ForeverMapToggles:Register({
        name = "Flight Hub",
        toggles = {
            {
                label = L.Options.NearestFlightPaths,
                order = 2,
                tooltip = L.Options.NearestFlightPathsTooltip,
                get = function()
                    return FlightHubDB.nearestFlightPathOnMap
                end,
                set = function(value)
                    SetOption("nearestFlightPathOnMap", value)
                end,
            },
            {
                label = L.Common.DrawRoads,
                order = 3,
                tooltip = L.Options.TurnsDrawingRoadsOnZone,
                get = ns.IsRoadDrawing,
                set = ns.SetRoadDrawing,
            },
        },
        getPlace = function()
            return FlightHubDB.mapTogglesPlace
        end,
        setPlace = function(place)
            FlightHubDB.mapTogglesPlace = place
        end,
        getCollapsed = function()
            return FlightHubDB.mapTogglesCollapsed
        end,
        setCollapsed = function(collapsed)
            FlightHubDB.mapTogglesCollapsed = collapsed
        end,
        -- The road drawing box starts just above the box of checkboxes.
        onSizeChanged = function()
            if ns.PlaceRoadDrawingBox then
                ns.PlaceRoadDrawingBox()
            end
        end,
    })
end

-- The height of each text template in templates.xml, and the room kept under its text.
local TEXT_TEMPLATES = {
    FlightHubSettingsTextTemplate = { height = 64, gap = 20 },
    FlightHubSettingsLineTemplate = { height = 20, gap = 8 },
    FlightHubSettingsDescriptionTemplate = { height = 62, gap = 20 },
}

-- Measures how high a text is when it wraps in the settings list. Never anchored, so never drawn.
local measureText = UIParent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")

local function TextHeight(text)
    local list = SettingsPanel and SettingsPanel.GetSettingsList and SettingsPanel:GetSettingsList()
    local width = list and list.ScrollBox and list.ScrollBox:GetWidth() or 0
    if width <= 0 then
        width = 600
    end
    -- The text has 37 to its left and 20 to its right (templates.xml).
    measureText:SetWidth(width - 57)
    measureText:SetText(text)
    return math.ceil(measureText:GetStringHeight())
end

-- A row of text, built on a template in templates.xml (wrapping text unless another is given).
-- The row grows when the text needs more lines than the template has room for, so no text is cut off.
local function CreateTextInitializer(text, template)
    template = template or "FlightHubSettingsTextTemplate"
    local size = TEXT_TEMPLATES[template]
    local initializer = Settings.CreateElementInitializer(template, {})
    hooksecurefunc(initializer, "InitFrame", function(_, frame)
        frame.Text:SetText(text)
    end)
    initializer.GetExtent = function()
        return math.max(size.height, 4 + TextHeight(text) + size.gap)
    end
    return initializer
end

-- A checkbox, with its tooltip also as text under it.
local function AddOption(category, layout, option)
    local setting = Settings.RegisterAddOnSetting(category, "FlightHub_" .. option.key, option.key,
        FlightHubDB, type(option.default), option.label, option.default)
    Settings.CreateCheckbox(category, setting, option.tooltip)
    setting:SetValueChangedCallback(function(_, value)
        option.apply(value)
        ForeverMapButton.Update()
        ForeverMapToggles.Update()
    end)
    layout:AddInitializer(CreateTextInitializer(option.tooltip, "FlightHubSettingsDescriptionTemplate"))
end

-- The About section: the icon, with the version and author from the .toc file beside it.
local function CreateAboutInitializer()
    local lines = {}
    for _, field in ipairs({ "Version", "Author" }) do
        local value = C_AddOns.GetAddOnMetadata(addonName, field)
        if value then
            table.insert(lines, NORMAL_FONT_COLOR:WrapTextInColorCode(L.About[field] .. ":") .. " " .. value)
        end
    end
    local initializer = Settings.CreateElementInitializer("FlightHubSettingsAboutTemplate", {})
    hooksecurefunc(initializer, "InitFrame", function(_, frame)
        frame.Icon:SetTexture(ns.ICON)
        frame.Text:SetText(table.concat(lines, "\n"))
    end)
    return initializer
end

local function RegisterSettings()
    -- The Flight Hub page: the description, Reset, About and the changelog; the options are
    -- on a page of their own for each area under it.
    local category, layout = Settings.RegisterVerticalLayoutCategory("Flight Hub")
    layout:AddInitializer(CreateTextInitializer(DESCRIPTION))

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L.Options.DrawingRoads))
    local locale = GetLocale()
    local lineTemplate = (locale == "enUS" or locale == "enGB") and "FlightHubSettingsLineTemplate" or nil
    for _, line in ipairs(DRAWING_ROADS) do
        layout:AddInitializer(CreateTextInitializer(line, lineTemplate))
    end

    -- A heading of its own, so the button is not read as part of drawing roads.
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L.Options.MapPositions))

    layout:AddInitializer(CreateSettingsButtonInitializer(L.Options.ResetMapPositions, L.Options.Reset, function()
        ForeverMapButton.ResetPlace()
        ForeverMapToggles.ResetPlace()
        FlightHubDB.roadDrawingBoxPlace = nil
        if ns.PlaceRoadDrawingBox then
            ns.PlaceRoadDrawingBox()
        end
        if ns.ResetArrowPlace then
            ns.ResetArrowPlace()
        end
    end, L.Options.PutsButtonOnWorldMap, true))

    layout:AddInitializer(CreateTextInitializer(
        L.Options.YouCanAlsoChangeOptions,
        "FlightHubSettingsLineTemplate"))

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L.Options.About))
    layout:AddInitializer(CreateAboutInitializer())

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L.Options.Changelog))
    for _, entry in ipairs(CHANGELOG) do
        layout:AddInitializer(CreateTextInitializer(NORMAL_FONT_COLOR:WrapTextInColorCode(
            entry.date and (entry.version .. " - " .. FormatDate(entry.date)) or entry.version), "FlightHubSettingsLineTemplate"))
        for _, change in ipairs(entry.changes) do
            layout:AddInitializer(CreateTextInitializer("- " .. change, "FlightHubSettingsLineTemplate"))
        end
    end

    for _, area in ipairs(AREAS) do
        local subcategory, subLayout = Settings.RegisterVerticalLayoutSubcategory(category, L.Areas[area])
        for _, option in ipairs(OPTIONS) do
            if option.area == area then
                AddOption(subcategory, subLayout, option)
            end
        end
    end
    Settings.RegisterAddOnCategory(category)

    function ns.OpenSettings()
        Settings.OpenToCategory(category:GetID())
    end
end

SLASH_FLIGHTHUB1 = "/flighthub"
SlashCmdList.FLIGHTHUB = function(text)
    local command, rest = (text or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if command:lower() == "road" then
        ns.HandleRoadCommand(rest)
    elseif ns.OpenSettings then
        ns.OpenSettings()
    end
end

local function SetupMap()
    -- The box of checkboxes first, as the road drawing box starts above it.
    RegisterMapToggles()
    ns.SetupFlightPaths()
    ns.SetupRoadDrawing()
    ns.SetupNearestFlightPath()
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    FlightHubDB = FlightHubDB or {}
    TakeOverFromMiniTweaker()
    ns.AddRoadsFromFile()
    -- Registering a setting also fills in its default value in FlightHubDB.
    RegisterSettings()
    ns.SetupArrow()
    ns.SetupMinimapRoute()

    -- The world map is loaded on demand in some game versions.
    if WorldMapFrame then
        SetupMap()
    else
        EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", SetupMap)
    end
    RegisterMapButton()

    for _, option in ipairs(OPTIONS) do
        option.apply(FlightHubDB[option.key])
    end
end)
