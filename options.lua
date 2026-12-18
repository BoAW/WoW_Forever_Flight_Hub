local addonName, ns = ...
local L = ns.L

-- Shown at the top of the Flight Hub page itself.
local DESCRIPTION = L["Flight Hub shows the flight paths on the zone maps and finds the way along the roads to the nearest ones. Draw the roads once with /flighthub road draw, and Flight Hub draws the ways to the three nearest flight paths and leads you to the one you click with an arrow. Each page under Flight Hub in the list holds the options for one part."]

-- How to draw the roads, shown under the description. Each English line fits on one line of the
-- page; in other languages the lines may wrap.
local DRAWING_ROADS = {
    L["1. Type /flighthub road draw, or tick Draw roads on the map, to start and stop drawing."],
    L["2. Click along a road on a zone map: each click adds a point and a line from the one before."],
    L["3. Click a point to join the road to it, or click a line to add a point in it."],
    L["4. Drag a point to move it. Right-click a point or a line to delete it."],
    L["5. End road in the box on the map starts a new road. Undo takes back the last change."],
    L["6. To join two zones, put a point at the edge of one, then click the same place on the next."],
    L["7. Hold down Shift and drag the map to move around a zoomed-in map while you draw."],
    L["8. The roads are saved when you type /reload or log out."],
    L["9. Type /flighthub road record to draw a road where you walk, and again to stop."],
}

-- Shown at the bottom of the Flight Hub page, newest version first. Each line must fit on
-- one line of the page. CHANGELOG.md holds the same.
local CHANGELOG = {
    {
        version = "0.2.0",
        date = "18 December 2026",
        changes = {
            "Roads for most zones of Kalimdor and the Eastern Kingdoms come with Flight Hub.",
            "Record a road where you walk with the Record button or /flighthub road record.",
        },
    },
    {
        version = "0.1.0",
        date = "7 December 2026",
        changes = {
            "Known and undiscovered flight paths on the zone maps, moved here from Mini Tweaker.",
            "Show the Alliance flight paths, the Horde flight paths and those for both factions.",
            "Draw the roads on the zone maps with /flighthub road draw; Shift and drag moves the map.",
            "The ways along the roads to the three nearest flight paths, each in its own colour.",
            "The distance along the roads under the name of a flight path you point at.",
            "Click a flight path to follow the way to it with an arrow under the minimap.",
            "The way you follow as a line on the minimap.",
            "A menu on the arrow: lock it, its size, the background colour, stop following.",
            "A button on the world map, shared with Mini Tweaker and Pet Map.",
            "A box of checkboxes on the map, shared with Mini Tweaker, which can be folded up.",
            "The roads and choices from Mini Tweaker are taken over the first time.",
        },
    },
}

-- The pages under Flight Hub in the settings list, in this order; the menu of the button on
-- the world map has the same parts.
local AREAS = { "Zone maps", "Following a flight path", "Factions" }

-- Every option of the addon, in the order they are shown on its page and in the menu of the
-- button on the world map. The tooltip is also shown as text under the option.
local OPTIONS = {
    {
        key = "knownFlightPathsOnMap",
        area = "Zone maps",
        label = L["Show known flight paths"],
        tooltip = L["Shows the flight paths you have learned on the zone maps, where the game itself does not show them."],
        default = true,
        apply = function()
            ns.UpdateFlightPaths()
        end,
    },
    {
        key = "undiscoveredFlightPathsOnMap",
        area = "Zone maps",
        label = L["Show undiscovered flight paths"],
        tooltip = L["Shows the flight paths you have not found yet on the zone maps, so you can see where to go to learn them."],
        default = false,
        apply = function()
            ns.UpdateFlightPaths()
        end,
    },
    {
        key = "nearestFlightPathOnMap",
        area = "Zone maps",
        label = L["Ways to nearest flight paths"],
        tooltip = L["Draws the way along the roads from you to the three nearest flight paths you can fly from, in blue, green and orange, with their names and distances. Point at a flight path to see its distance. Needs the roads drawn with /flighthub road draw."],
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
        area = "Following a flight path",
        label = L["Arrow under the minimap"],
        tooltip = L["With Ways to nearest flight paths on, click a flight path on a zone map to follow the way to it, and click it again to stop. The arrow points along the roads to where you should go next. Right-click it for its menu: lock it, its size, the background colour, or stop following."],
        default = true,
        apply = function()
            ns.UpdateArrow()
        end,
    },
    {
        key = "followMinimapRoute",
        area = "Following a flight path",
        label = L["Way drawn on the minimap"],
        tooltip = L["Draws the way to the flight path you follow as a line on the minimap, in the colour of the way on the zone map. It turns with the minimap when Rotate Minimap is on."],
        default = true,
        apply = function()
            ns.UpdateMinimapRoute()
        end,
    },
    {
        key = "allianceOnMap",
        area = "Factions",
        label = L["Alliance flight paths"],
        tooltip = L["Shows the flight paths only the Alliance can fly from on the zone maps. This is only what the maps show: the ways to the nearest flight paths always use those of your own faction."],
        default = true,
        apply = function()
            ns.UpdateFlightPaths()
        end,
    },
    {
        key = "hordeOnMap",
        area = "Factions",
        label = L["Horde flight paths"],
        tooltip = L["Shows the flight paths only the Horde can fly from on the zone maps. This is only what the maps show: the ways to the nearest flight paths always use those of your own faction."],
        default = true,
        apply = function()
            ns.UpdateFlightPaths()
        end,
    },
    {
        key = "bothFactionsOnMap",
        area = "Factions",
        label = L["Flight paths for both factions"],
        tooltip = L["Shows the flight paths both the Alliance and the Horde can fly from on the zone maps, such as those of the goblin towns."],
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
                root:CreateTitle(L[area])
                AddCheckboxes(root, area)
            end
        end,
        addTooltip = function(tooltip)
            tooltip:AddLine("Flight Hub")
            tooltip:AddLine(L["Click to choose what the map shows."], 1, 1, 1)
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
                label = L["Nearest flight paths"],
                order = 2,
                tooltip = L["Shows the way along the roads to the three nearest flight paths on the zone maps. Click a flight path to follow the way to it, and again to stop."],
                get = function()
                    return FlightHubDB.nearestFlightPathOnMap
                end,
                set = function(value)
                    SetOption("nearestFlightPathOnMap", value)
                end,
            },
            {
                label = L["Draw roads"],
                order = 3,
                tooltip = L["Turns drawing roads on the zone maps on and off, as /flighthub road start and stop do."],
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

-- A row of text, built on a template in templates.xml (wrapping text unless another is given).
local function CreateTextInitializer(text, template)
    local initializer = Settings.CreateElementInitializer(template or "FlightHubSettingsTextTemplate", {})
    hooksecurefunc(initializer, "InitFrame", function(_, frame)
        frame.Text:SetText(text)
    end)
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
            table.insert(lines, NORMAL_FONT_COLOR:WrapTextInColorCode(L[field] .. ":") .. " " .. value)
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

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L["Drawing roads"]))
    local locale = GetLocale()
    local lineTemplate = (locale == "enUS" or locale == "enGB") and "FlightHubSettingsLineTemplate" or nil
    for _, line in ipairs(DRAWING_ROADS) do
        layout:AddInitializer(CreateTextInitializer(line, lineTemplate))
    end

    -- A heading of its own, so the button is not read as part of drawing roads.
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L["Map positions"]))

    layout:AddInitializer(CreateSettingsButtonInitializer(L["Reset map positions"], L["Reset"], function()
        ForeverMapButton.ResetPlace()
        ForeverMapToggles.ResetPlace()
        FlightHubDB.roadDrawingBoxPlace = nil
        if ns.PlaceRoadDrawingBox then
            ns.PlaceRoadDrawingBox()
        end
        if ns.ResetArrowPlace then
            ns.ResetArrowPlace()
        end
    end, L["Puts the button on the world map back in the top right corner, and the box with Nearest flight paths and the road drawing box in the bottom left corner. The arrow goes back under the minimap."], true))

    layout:AddInitializer(CreateTextInitializer(
        L["You can also change the options with the button in the top right corner of the world map."],
        "FlightHubSettingsLineTemplate"))

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L["About"]))
    layout:AddInitializer(CreateAboutInitializer())

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L["Changelog"]))
    for _, entry in ipairs(CHANGELOG) do
        layout:AddInitializer(CreateTextInitializer(NORMAL_FONT_COLOR:WrapTextInColorCode(
            entry.version .. " - " .. (entry.date or L["Not released yet"])), "FlightHubSettingsLineTemplate"))
        for _, change in ipairs(entry.changes) do
            layout:AddInitializer(CreateTextInitializer("- " .. change, "FlightHubSettingsLineTemplate"))
        end
    end

    for _, area in ipairs(AREAS) do
        local subcategory, subLayout = Settings.RegisterVerticalLayoutSubcategory(category, L[area])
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
