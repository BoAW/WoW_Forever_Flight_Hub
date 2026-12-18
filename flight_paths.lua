local _, ns = ...
local L = ns.L

-- Known and, if chosen, undiscovered flight paths on the zone maps where the game itself does
-- not show them (C_TaxiMap.ShouldMapShowTaxiNodes is false there on this server). Built on the
-- game's own provider and pins, so icons, tooltips and map tracking stay the same.
local flightPathProvider

ns.FLIGHT_PATH_FACTIONS = {
    [Enum.FlightPathFaction.Alliance] = "alliance",
    [Enum.FlightPathFaction.Horde] = "horde",
}

-- The towers of the Eastern Plaguelands world PvP objective. None of them can be learned (no
-- character bit in TaxiNodes). The faction holding Plaguewood Tower may fly from there with
-- William Kielar to the other three, which are only his destinations and are never shown.
ns.NONEXISTENT_TAXI_NODES = {
    [85] = true, -- Northpass Tower, Eastern Plaguelands
    [86] = true, -- Eastwall Tower, Eastern Plaguelands
    [87] = true, -- Crown Guard Tower, Eastern Plaguelands
    -- An old node the game still gives, on the same spot as Ratchet's flight master.
    [3208] = true, -- zzOLDPowderfuse Port, Riverglades
}

-- Whether the game gives a node that is not there: one of the nodes above, or one whose name
-- starts with zzOLD, which marks a name no longer in use in the game's data.
function ns.IsNonexistentTaxiNode(info)
    return ns.NONEXISTENT_TAXI_NODES[info.nodeID] or (info.name and info.name:find("^zzOLD") ~= nil) or false
end
ns.PLAGUEWOOD_TOWER_TAXI_NODE = 84

-- The flight masters in Nighthaven, Moonglade, fly druids only (to Rut'theran Village and
-- Thunder Bluff); everyone else uses the Moonglade flight masters (49 and 69).
local DRUID_ONLY_TAXI_NODES = {
    [62] = true, -- Nighthaven, Moonglade (Alliance)
    [63] = true, -- Nighthaven, Moonglade (Horde)
}
local DRUID_ONLY_DESCRIPTION = L["Druids only"]

-- Whether the player's class may use a flight path at all.
function ns.IsTaxiNodeForPlayerClass(nodeID)
    if DRUID_ONLY_TAXI_NODES[nodeID] then
        return select(2, UnitClass("player")) == "DRUID"
    end
    return true
end
local PLAGUEWOOD_TOWER_DESCRIPTION = L["Flights to the other towers\nwhen your faction controls Plaguewood Tower"]
-- The area POI the game shows on the map while a faction controls Plaguewood Tower (AreaPOI;
-- the contested and progressing POIs are not control).
local PLAGUEWOOD_TOWER_CONTROLLED_POIS = {
    Alliance = 1761,
    Horde = 1762,
}

-- Whether the flight paths of a faction are shown, by the Show Alliance, Show Horde and Show
-- Both options, whichever faction the player is. Flight paths of no faction count as for both.
local function IsFactionShown(faction)
    if faction == "alliance" then
        return FlightHubDB.allianceOnMap
    elseif faction == "horde" then
        return FlightHubDB.hordeOnMap
    end
    return FlightHubDB.bothFactionsOnMap
end

-- Flight path icons closer than this (part of the map's width or height) count as on top of
-- each other, e.g. the Alliance and Horde flight masters for druids in Nighthaven, Moonglade.
local OVERLAP_DISTANCE = 0.012

-- Where a flight path really is on the map, also when its icon has been moved aside.
function ns.GetFlightPointPinPosition(pin)
    if pin.flightHubX then
        return pin.flightHubX, pin.flightHubY
    end
    return pin:GetPosition()
end

-- The space between the middles of icons moved apart, as part of an icon's width; the picture
-- does not fill the icon, so less than a whole width still keeps them apart.
local SPREAD_PART_OF_WIDTH = 0.4

-- Moves icons that lie on top of each other apart side by side, so each can be seen and
-- pointed at. Their real positions are kept on the pins.
local function SpreadOverlappingPins(pins, map)
    local canvasWidth = map:GetCanvas():GetWidth()
    if not canvasWidth or canvasWidth <= 0 then
        return
    end
    local grouped = {}
    for index, pin in ipairs(pins) do
        if not grouped[pin] then
            local x, y = pin:GetPosition()
            local group = { pin }
            grouped[pin] = true
            for other = index + 1, #pins do
                local otherPin = pins[other]
                local otherX, otherY = otherPin:GetPosition()
                if not grouped[otherPin] and math.abs(otherX - x) < OVERLAP_DISTANCE
                    and math.abs(otherY - y) < OVERLAP_DISTANCE then
                    grouped[otherPin] = true
                    table.insert(group, otherPin)
                end
            end
            if #group > 1 then
                local step = pin:GetWidth() * pin:GetScale() * SPREAD_PART_OF_WIDTH / canvasWidth
                for position, groupPin in ipairs(group) do
                    local pinX, pinY = groupPin:GetPosition()
                    groupPin.flightHubX, groupPin.flightHubY = pinX, pinY
                    groupPin:SetPosition(x + (position - (#group + 1) / 2) * step, y)
                end
            end
        end
    end
end

-- Whether the player's own faction controls Plaguewood Tower, by the area POI the map shows.
local function DoesOwnFactionControlPlaguewood(mapID)
    local controlledPOI = PLAGUEWOOD_TOWER_CONTROLLED_POIS[UnitFactionGroup("player")]
    if not controlledPOI then
        return false
    end
    for _, areaPoiID in ipairs(C_AreaPoiInfo.GetAreaPOIForMap(mapID) or {}) do
        if areaPoiID == controlledPOI then
            return true
        end
    end
    return false
end

function ns.SetupFlightPaths()
    flightPathProvider = CreateFromMixins(FlightPointDataProviderMixin)

    function flightPathProvider:RemoveAllData()
        self:GetMap():RemoveAllPinsByTemplate("FlightHubFlightPointPinTemplate")
    end

    function flightPathProvider:RefreshAllData()
        self:RemoveAllData()
        if ns.WaitForCombatEnd(self) then
            return
        end
        local showKnown = FlightHubDB.knownFlightPathsOnMap
        local showUndiscovered = FlightHubDB.undiscoveredFlightPathsOnMap
        if not (showKnown or showUndiscovered) then
            return
        end

        local mapID = self:GetMap():GetMapID()
        local mapInfo = mapID and C_Map.GetMapInfo(mapID)
        -- Where the game shows them, its own provider already draws them.
        if not (mapInfo and mapInfo.mapType == Enum.UIMapType.Zone)
            or C_TaxiMap.ShouldMapShowTaxiNodes(mapID) then
            return
        end

        local pins = {}
        for _, taxiNodeInfo in ipairs(C_TaxiMap.GetTaxiNodesForMap(mapID) or {}) do
            local isPlaguewood = taxiNodeInfo.nodeID == ns.PLAGUEWOOD_TOWER_TAXI_NODE
            -- Plaguewood Tower can be neither known nor discovered, so either option shows it,
            -- but only while the player's own faction controls the tower.
            local wanted
            if isPlaguewood then
                wanted = DoesOwnFactionControlPlaguewood(mapID)
            else
                wanted = taxiNodeInfo.isUndiscovered and showUndiscovered
                    or not taxiNodeInfo.isUndiscovered and showKnown
            end
            -- By the faction options, not by the player's faction as the game's provider does.
            if wanted and not ns.IsNonexistentTaxiNode(taxiNodeInfo)
                and IsFactionShown(ns.FLIGHT_PATH_FACTIONS[taxiNodeInfo.faction]) then
                if isPlaguewood then
                    taxiNodeInfo.description = PLAGUEWOOD_TOWER_DESCRIPTION
                elseif taxiNodeInfo.isUndiscovered then
                    -- The same tooltip text as the game's own provider gives them.
                    if taxiNodeInfo.faction == Enum.FlightPathFaction.Horde then
                        taxiNodeInfo.description = UNDISCOVERED_FACTION_FLIGHTPOINT:format(FACTION_HORDE)
                    elseif taxiNodeInfo.faction == Enum.FlightPathFaction.Alliance then
                        taxiNodeInfo.description = UNDISCOVERED_FACTION_FLIGHTPOINT:format(FACTION_ALLIANCE)
                    else
                        taxiNodeInfo.description = UNDISCOVERED_NEUTRAL_FLIGHTPOINT
                    end
                end
                if DRUID_ONLY_TAXI_NODES[taxiNodeInfo.nodeID] then
                    taxiNodeInfo.description = taxiNodeInfo.description
                        and taxiNodeInfo.description .. "\n" .. DRUID_ONLY_DESCRIPTION
                        or DRUID_ONLY_DESCRIPTION
                end
                local pin = self:GetMap():AcquirePin("FlightHubFlightPointPinTemplate", taxiNodeInfo)
                pin.flightHubX, pin.flightHubY = nil, nil
                table.insert(pins, pin)
            end
        end
        SpreadOverlappingPins(pins, self:GetMap())
    end

    WorldMapFrame:AddDataProvider(flightPathProvider)

    -- Plaguewood Tower comes and goes with tower control while the map is open.
    local poiEvents = CreateFrame("Frame")
    poiEvents:RegisterEvent("AREA_POIS_UPDATED")
    poiEvents:SetScript("OnEvent", function()
        ns.UpdateFlightPaths()
    end)
end

function ns.UpdateFlightPaths()
    if flightPathProvider and flightPathProvider:GetMap() then
        flightPathProvider:RefreshAllData()
    end
end
