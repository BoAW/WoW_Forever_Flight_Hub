local _, ns = ...
local L = ns.L

-- The nearest flight paths along the roads drawn with /flighthub road draw. On the zone maps
-- of the player's continent, lines go from the player along the roads to the three nearest
-- flight masters of the player's own faction or of no faction, known or not yet found, each
-- in its own colour with its name and the distance. The player and each flight master are
-- joined to the nearest place on a road in a straight line. A click on a flight path follows
-- the way to it, with an arrow (arrow.lua) that points along the roads.

local LINK_YARDS = 300      -- farthest from a road the player or a flight master is joined to it
local TICK = 1              -- seconds between new routes while the map is open or a way is followed
local ROUTES = 3            -- the nearest flight masters a way is drawn to
local ARRIVE_YARDS = 20     -- this close to the flight path being followed, it has been reached
-- The colour of each way, nearest first: the line, and a lighter one for its text, which has
-- a dark outline so it can be read on any part of the map.
local ROUTE_COLORS = {
    { line = { 0.10, 0.45, 1.00 }, text = { 0.45, 0.70, 1.00 } }, -- blue
    { line = { 0.10, 0.70, 0.15 }, text = { 0.40, 0.90, 0.40 } }, -- green
    { line = { 1.00, 0.55, 0.00 }, text = { 1.00, 0.70, 0.30 } }, -- orange
}
-- The way to a followed flight path that is not one of the nearest.
local FOLLOW_COLOR = { line = { 0.70, 0.25, 0.95 }, text = { 0.85, 0.60, 1.00 } } -- purple
local LABEL_COLOR = { 1.00, 1.00, 1.00 }
local ROUTE_THICKNESS = 4
local FOLLOW_THICKNESS = 6  -- the way being followed is drawn thicker
local END_SIZE = 10
local LABEL_SIZE = 13

-- Why there is no way to a followed flight path, as the chat says it, by the status shown
-- under its name.
local NO_WAY_REASONS = {
    ["No road drawn nearby"] = L["no road is drawn near you"],
    ["No road drawn to here"] = L["no road is drawn to it"],
    ["On another continent"] = L["it is on another continent"],
}

local function Say(text)
    print("Flight Hub: " .. text)
end

local mapDrawing, ticker
local network                -- the roads and flight masters of one continent, worked out once

-- Binary heap of { node, distance }, smallest distance first.
local function HeapPush(heap, node, distance)
    local item = { node, distance }
    table.insert(heap, item)
    local i = #heap
    while i > 1 do
        local parent = math.floor(i / 2)
        if heap[parent][2] <= distance then
            break
        end
        heap[i], heap[parent] = heap[parent], item
        i = parent
    end
end

local function HeapPop(heap)
    local top = heap[1]
    local last = table.remove(heap)
    if #heap > 0 then
        heap[1] = last
        local i = 1
        while true do
            local left, right, smallest = i * 2, i * 2 + 1, i
            if heap[left] and heap[left][2] < heap[smallest][2] then
                smallest = left
            end
            if heap[right] and heap[right][2] < heap[smallest][2] then
                smallest = right
            end
            if smallest == i then
                break
            end
            heap[i], heap[smallest] = heap[smallest], heap[i]
            i = smallest
        end
    end
    return top
end

local function Distance(x1, y1, x2, y2)
    return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2)
end

-- The nearest place on a road to x, y within LINK_YARDS: { edge, t, x, y, gap }, where t
-- is how far along the edge from its a end (0 to 1) and gap the straight distance to it.
local function NearestOnRoad(edges, x, y)
    local nearest
    for index, edge in ipairs(edges) do
        local dx, dy = edge.bx - edge.ax, edge.by - edge.ay
        local lengthSquared = dx * dx + dy * dy
        local t = 0
        if lengthSquared > 0 then
            t = math.min(math.max(((x - edge.ax) * dx + (y - edge.ay) * dy) / lengthSquared, 0), 1)
        end
        local px, py = edge.ax + t * dx, edge.ay + t * dy
        local gap = Distance(x, y, px, py)
        if gap <= LINK_YARDS and (not nearest or gap < nearest.gap) then
            nearest = { edge = index, t = t, x = px, y = py, gap = gap }
        end
    end
    return nearest
end

local function GetContinentMapID(mapID)
    local info = C_Map.GetMapInfo(mapID)
    while info and info.mapType ~= Enum.UIMapType.Continent do
        info = info.parentMapID and info.parentMapID ~= 0 and C_Map.GetMapInfo(info.parentMapID)
    end
    return info and info.mapID
end

-- The flight masters on a continent the player can fly from: own faction or none.
local function GetFlightMasters(continentMapID, continentID)
    local ownFaction = (UnitFactionGroup("player") or ""):lower()
    local masters, seen = {}, {}
    for _, zone in ipairs(C_Map.GetMapChildrenInfo(continentMapID, Enum.UIMapType.Zone, true) or {}) do
        for _, info in ipairs(C_TaxiMap.GetTaxiNodesForMap(zone.mapID) or {}) do
            local faction = ns.FLIGHT_PATH_FACTIONS[info.faction]
            -- Plaguewood Tower only flies to the other towers, so it is no way to travel.
            if not seen[info.nodeID] and info.position and not ns.IsNonexistentTaxiNode(info)
                and info.nodeID ~= ns.PLAGUEWOOD_TOWER_TAXI_NODE
                and ns.IsTaxiNodeForPlayerClass(info.nodeID)
                and (faction == nil or faction == ownFaction) then
                local x, y = info.position:GetXY()
                local masterContinent, worldX, worldY = ns.MapToWorld(zone.mapID, x, y)
                if masterContinent == continentID then
                    seen[info.nodeID] = true
                    table.insert(masters, { name = info.name, x = worldX, y = worldY })
                end
            end
        end
    end
    return masters
end

-- The shortest ways along the roads from the points already in dist, which the heap holds.
-- via is the point each way came from.
local function Search(neighbours, dist, via, heap)
    local done = {}
    while #heap > 0 do
        local item = HeapPop(heap)
        local node = item[1]
        if not done[node] and item[2] <= dist[node] then
            done[node] = true
            for _, neighbour in ipairs(neighbours[node] or {}) do
                local other, length = neighbour[1], neighbour[2]
                local distance = dist[node] + length
                if not dist[other] or distance < dist[other] then
                    dist[other], via[other] = distance, node
                    HeapPush(heap, other, distance)
                end
            end
        end
    end
end

-- Starts a search at a place on a road, from both ends of its edge, with the yards from
-- the place (and its gap off the road) to each end.
local function StartAt(edges, place, dist, heap)
    local edge = edges[place.edge]
    for _, endPoint in ipairs({ { edge.a, place.t }, { edge.b, 1 - place.t } }) do
        local node, share = endPoint[1], endPoint[2]
        local distance = place.gap + share * edge.length
        if not dist[node] or distance < dist[node] then
            dist[node] = distance
            HeapPush(heap, node, distance)
        end
    end
end

-- The roads and flight masters of a continent: each flight master joined to its nearest road.
local function BuildNetwork(continentMapID, continentID)
    local roads = ns.Roads()
    local edges, neighbours = {}, {}
    for _, edge in ipairs(roads.edges) do
        local aContinent, ax, ay = ns.RoadNodeWorld(edge.a)
        local bContinent, bx, by = ns.RoadNodeWorld(edge.b)
        if aContinent == continentID and bContinent == continentID then
            local length = Distance(ax, ay, bx, by)
            table.insert(edges, { a = edge.a, b = edge.b, ax = ax, ay = ay, bx = bx, by = by, length = length })
            neighbours[edge.a] = neighbours[edge.a] or {}
            neighbours[edge.b] = neighbours[edge.b] or {}
            table.insert(neighbours[edge.a], { edge.b, length })
            table.insert(neighbours[edge.b], { edge.a, length })
        end
    end

    local masters = GetFlightMasters(continentMapID, continentID)
    for _, master in ipairs(masters) do
        master.link = NearestOnRoad(edges, master.x, master.y)
    end

    return {
        key = continentID .. ":" .. ns.roadsVersion,
        edges = edges, neighbours = neighbours, masters = masters,
    }
end

local function EnsureNetwork(continentMapID, continentID)
    local key = continentID .. ":" .. ns.roadsVersion
    if not network or network.key ~= key then
        network = BuildNetwork(continentMapID, continentID)
    end
end

-- The shortest ways along the roads from a place to every road point: where the place joins
-- the road, and for each road point the yards (dist) and the point before it (via); or nil
-- when no road is near the place.
local function SearchFrom(x, y)
    local start = NearestOnRoad(network.edges, x, y)
    if not start then
        return nil
    end
    local dist, via, heap = {}, {}, {}
    StartAt(network.edges, start, dist, heap)
    Search(network.neighbours, dist, via, heap)
    return { x = x, y = y, start = start, dist = dist, via = via }
end

-- The yards along the roads from the search's place to a place joined to the road at link,
-- and the last road point on the way (nil when the way stays on the start's own road); or nil
-- when no road joins them.
local function WayTo(search, link)
    local edges = network.edges
    local start = search.start
    local best, lastNode
    if start.edge == link.edge then
        best = start.gap + math.abs(start.t - link.t) * edges[start.edge].length + link.gap
    end
    local edge = edges[link.edge]
    for _, endPoint in ipairs({ { edge.a, link.t }, { edge.b, 1 - link.t } }) do
        local node, share = endPoint[1], endPoint[2]
        if search.dist[node] then
            local yards = search.dist[node] + share * edge.length + link.gap
            if not best or yards < best then
                best, lastNode = yards, node
            end
        end
    end
    return best, lastNode
end

-- The world points along a way found with WayTo, from the search's place to x, y.
local function WayPoints(search, link, lastNode, x, y)
    local backwards = {}
    local node = lastNode
    while node do
        table.insert(backwards, node)
        node = search.via[node]
    end
    local points = { { search.x, search.y }, { search.start.x, search.start.y } }
    for i = #backwards, 1, -1 do
        local _, nodeX, nodeY = ns.RoadNodeWorld(backwards[i])
        table.insert(points, { nodeX, nodeY })
    end
    table.insert(points, { link.x, link.y })
    table.insert(points, { x, y })
    return points
end

-- Yards along the roads from one place to another on the continent. Returns nil and
-- "from" or "to" when that end is not near a road, or nil and "apart" when no road joins them.
local function RoadYards(continentMapID, continentID, fromX, fromY, toX, toY)
    EnsureNetwork(continentMapID, continentID)
    local search = SearchFrom(fromX, fromY)
    if not search then
        return nil, "from"
    end
    local target = NearestOnRoad(network.edges, toX, toY)
    if not target then
        return nil, "to"
    end
    local yards = WayTo(search, target)
    if not yards then
        return nil, "apart"
    end
    return yards
end

-- The player's continent and world position: continentID, continent map ID, x, y; or nil.
local function PlayerWorld()
    local playerMapID = C_Map.GetBestMapForUnit("player")
    local position = playerMapID and C_Map.GetPlayerMapPosition(playerMapID, "player")
    if not position then
        return nil
    end
    local continentID, x, y = ns.MapToWorld(playerMapID, position:GetXY())
    local continentMapID = GetContinentMapID(playerMapID)
    if not (continentID and continentMapID) then
        return nil
    end
    return continentID, continentMapID, x, y
end

-- The flight path being followed, chosen by clicking it on a zone map: { name, continentID,
-- x, y }, and where it joins the road (link) for the roads of network key linkKey.
local following

-- The ways worked out last: { continentID, x, y, noRoad, routes, followed, followStatus }.
-- routes are the ways to the nearest flight masters, nearest first: { name, x, y, yards,
-- points }; followed is the way to the flight path being followed, with its colour.
local current

local function IsMapRouteWanted()
    return FlightHubDB.nearestFlightPathOnMap and WorldMapFrame and WorldMapFrame:IsShown()
end

local function IsFollowedMaster(master)
    return following and Distance(master.x, master.y, following.x, following.y) < 5
end

local function WorkOutNearest(search)
    local found = {}
    for _, master in ipairs(network.masters) do
        if master.link then
            local yards, lastNode = WayTo(search, master.link)
            if yards then
                table.insert(found, { master = master, yards = yards, lastNode = lastNode })
            end
        end
    end
    table.sort(found, function(a, b)
        return a.yards < b.yards
    end)
    for i = 1, math.min(ROUTES, #found) do
        local master = found[i].master
        table.insert(current.routes, {
            name = master.name, x = master.x, y = master.y, yards = found[i].yards,
            points = WayPoints(search, master.link, found[i].lastNode, master.x, master.y),
            color = ROUTE_COLORS[i], followed = IsFollowedMaster(master),
        })
    end
end

local function WorkOutFollowed(search)
    if following.continentID ~= current.continentID then
        current.followStatus = "On another continent"
        return
    end
    if not search then
        current.followStatus = "No road drawn nearby"
        return
    end
    if following.linkKey ~= network.key then
        following.link = NearestOnRoad(network.edges, following.x, following.y)
        following.linkKey = network.key
    end
    local yards, lastNode
    if following.link then
        yards, lastNode = WayTo(search, following.link)
    end
    if not yards then
        current.followStatus = "No road drawn to here"
        return
    end
    local color = FOLLOW_COLOR
    for _, route in ipairs(current.routes) do
        if route.followed then
            color = route.color
        end
    end
    current.followed = {
        name = following.name, x = following.x, y = following.y, yards = yards, color = color,
        points = WayPoints(search, following.link, lastNode, following.x, following.y),
    }
end

-- Works out the ways from where the player stands now.
local function WorkOut()
    current = nil
    if following and UnitOnTaxi("player") then
        -- On a flight, so the flight path has been reached.
        following = nil
    end
    local continentID, continentMapID, playerX, playerY = PlayerWorld()
    if not continentID or UnitOnTaxi("player") then
        return
    end
    if following and following.continentID == continentID
        and Distance(playerX, playerY, following.x, following.y) <= ARRIVE_YARDS then
        Say(L["You have reached %s."]:format(following.name))
        following = nil
    end
    if not (following or IsMapRouteWanted()) then
        return
    end

    EnsureNetwork(continentMapID, continentID)
    current = { continentID = continentID, x = playerX, y = playerY, routes = {} }
    local search = SearchFrom(playerX, playerY)
    current.noRoad = not search
    -- Also while only following, so the followed way keeps its colour with the map closed.
    if search then
        WorkOutNearest(search)
    end
    if following then
        WorkOutFollowed(search)
    end
end

-- Adds the yards along the roads from the player to a flight path to what the map shows
-- for it: the map writes a flight path's name at its top, or else a tooltip shows it.
-- refresh is true when it is worked out again while the mouse stays on the flight path.
local function AddRoadDistance(pin, refresh)
    if not FlightHubDB.nearestFlightPathOnMap then
        return
    end
    -- A tooltip line can not be changed, only added, so a tooltip keeps its first one.
    local inTooltip = GameTooltip:GetOwner() == pin
    if refresh and inTooltip then
        return
    end
    local map = pin:GetMap()
    local mapID = map and map:GetMapID()
    local pinX, pinY = ns.GetFlightPointPinPosition(pin)
    local continentID, continentMapID, playerX, playerY = PlayerWorld()
    if not (mapID and pinX and continentID) then
        return
    end
    local pinContinent, targetX, targetY = ns.MapToWorld(mapID, pinX, pinY)
    if pinContinent ~= continentID then
        return
    end
    local yards, missing = RoadYards(continentMapID, continentID, playerX, playerY, targetX, targetY)
    local text
    if yards then
        text = L["Along the roads: %d yards"]:format(math.floor(yards + 0.5))
    elseif missing == "from" then
        text = L["No road drawn nearby"]
    else
        text = L["No road drawn to here"]
    end
    text = text .. "\n" .. L["Click to follow the way, and again to stop"]

    if inTooltip then
        GameTooltip:AddLine(text, 1, 1, 1)
        GameTooltip:Show()
    elseif pin.name and MAP_AREA_LABEL_TYPE then
        -- The same name label again, with the distance under its description.
        local description = pin.description and pin.description ~= "" and (pin.description .. "\n" .. text) or text
        map:TriggerEvent("SetAreaLabel", MAP_AREA_LABEL_TYPE.POI, pin.name, description)
    end
end

local function IsInside(x, y)
    return x and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

-- Draws the part of a way inside the shown map. Returns where the way ends on the map when
-- that is inside it, else where the way last leaves the map, and whether it ends inside.
local function DrawWay(continentID, mapID, points, color, thickness)
    local previousX, previousY, exitX, exitY
    for _, point in ipairs(points) do
        local x, y = ns.WorldToMap(continentID, point[1], point[2], mapID)
        if x and previousX and (x ~= previousX or y ~= previousY) then
            local startX, startY, endX, endY = ns.ClipToMap(previousX, previousY, x, y)
            if startX and (startX ~= endX or startY ~= endY) then
                mapDrawing.Line(startX, startY, endX, endY, color, thickness)
                exitX, exitY = endX, endY
            end
        end
        previousX, previousY = x, y
    end
    if IsInside(previousX, previousY) then
        mapDrawing.Dot(previousX, previousY, color, END_SIZE + thickness - ROUTE_THICKNESS)
        return previousX, previousY, true
    end
    return exitX, exitY, false
end

local function UpdateRoute()
    mapDrawing.Begin()
    if not (current and WorldMapFrame:IsShown()) then
        return
    end
    -- The ways are worked out from the player's own zone, and drawn on any zone map of the
    -- same continent: the part of them inside that map.
    local mapID = ns.ShownZoneMapID()
    if not mapID or ns.MapToWorld(mapID, 0.5, 0.5) ~= current.continentID then
        return
    end
    local continentID = current.continentID

    if current.noRoad and FlightHubDB.nearestFlightPathOnMap then
        local playerMapX, playerMapY = ns.WorldToMap(continentID, current.x, current.y, mapID)
        if IsInside(playerMapX, playerMapY) then
            mapDrawing.Label(playerMapX, playerMapY, L["No road drawn nearby"], LABEL_COLOR, LABEL_SIZE, 12)
        end
    end

    -- The farthest first, so the nearer ones lie on top where they share a road, and the
    -- followed one on top of all.
    local ways = {}
    for i = #current.routes, 1, -1 do
        if FlightHubDB.nearestFlightPathOnMap and not current.routes[i].followed then
            table.insert(ways, { way = current.routes[i], color = current.routes[i].color, thickness = ROUTE_THICKNESS })
        end
    end
    if current.followed then
        table.insert(ways, { way = current.followed, color = current.followed.color, thickness = FOLLOW_THICKNESS })
    end

    -- Texts close to each other are put above (or below) one another.
    local placed = {}
    for _, item in ipairs(ways) do
        local x, y = DrawWay(continentID, mapID, item.way.points, item.color.line, item.thickness)
        if x then
            local below = y < 0.05
            local step = 0
            for _, other in ipairs(placed) do
                if mapDrawing.Pixels(x, y, other[1], other[2]) < 40 then
                    step = step + 1
                end
            end
            table.insert(placed, { x, y })
            local offsetY = below and (-28 - step * 15) or (12 + step * 15)
            mapDrawing.Label(x, y, L["%s - %d yards"]:format(item.way.name, math.floor(item.way.yards + 0.5)),
                item.color.text, LABEL_SIZE, offsetY)
        end
    end
end

-- The flight path the mouse is on, so its distance follows the player like the route does.
local hoveredPin
local hookedPins = {}
local lastFollowTime

local function FollowPin(pin)
    local map = pin:GetMap()
    local mapID = map and map:GetMapID()
    local pinX, pinY = ns.GetFlightPointPinPosition(pin)
    if not (mapID and pinX) then
        return
    end
    local continentID, x, y = ns.MapToWorld(mapID, pinX, pinY)
    if not continentID then
        return
    end
    local name = pin.name or L["the flight path"]
    -- A click on the flight path already followed stops following it.
    if following and following.continentID == continentID and Distance(x, y, following.x, following.y) < 5 then
        following = nil
        Say(L["Stopped following the way to %s."]:format(name))
        ns.UpdateNearestFlightPath()
        return
    end
    following = { name = name, continentID = continentID, x = x, y = y }
    ns.UpdateNearestFlightPath()
    -- Without a way the arrow is not shown, only the box with the name and why.
    local _, followed, status = ns.FollowedWay()
    if not following then
        return
    end
    local stop = FlightHubDB.followArrow
        and (followed and L["Right-click the arrow for its menu, or click the flight path again to stop."]
            or L["Right-click the box with the name for its menu, or click the flight path again to stop."])
        or L["Click the flight path again to stop."]
    if followed then
        Say(L["Following the way to %s. %s"]:format(name, stop))
    else
        Say(L["Following the way to %s, but there is no way to show yet: %s. %s"]:format(name,
            NO_WAY_REASONS[status] or L["no road is drawn"], stop))
    end
end

-- A left click on the flight path the mouse is on starts following it. Returns true when
-- the click was used for that, so the map does nothing else with it.
local function FollowHoveredPin(button)
    if button ~= "LeftButton" or not FlightHubDB.nearestFlightPathOnMap then
        return false
    end
    if not (hoveredPin and hoveredPin:IsShown() and hoveredPin:IsMouseOver()) then
        return false
    end
    -- The same click can come both from the map and from the flight path itself.
    if lastFollowTime ~= GetTime() then
        lastFollowTime = GetTime()
        FollowPin(hoveredPin)
    end
    return true
end

local function OnPinEnter(pin)
    hoveredPin = pin
    if not hookedPins[pin] then
        hookedPins[pin] = true
        pin:HookScript("OnMouseUp", function(_, button)
            FollowHoveredPin(button)
        end)
    end
    AddRoadDistance(pin)
end

local function OnPinLeave(pin)
    if hoveredPin == pin then
        hoveredPin = nil
    end
end

local function RefreshHoveredPin()
    if not hoveredPin then
        return
    end
    -- Only while the mouse is still on it, so the name is not shown again after it has left.
    if hoveredPin:IsShown() and hoveredPin:IsMouseOver() then
        AddRoadDistance(hoveredPin, true)
    else
        hoveredPin = nil
    end
end

local function StartOrStopTicker()
    local wanted = IsMapRouteWanted() or following
    if wanted and not ticker then
        ticker = C_Timer.NewTicker(TICK, function()
            WorkOut()
            UpdateRoute()
            RefreshHoveredPin()
            ns.UpdateArrow()
            ns.UpdateMinimapRoute()
            StartOrStopTicker()
        end)
    elseif not wanted and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

function ns.UpdateNearestFlightPath()
    if not mapDrawing then
        return
    end
    WorkOut()
    StartOrStopTicker()
    UpdateRoute()
    ns.UpdateArrow()
    ns.UpdateMinimapRoute()
end

-- The flight path being followed, the way to it (nil when there is none) and, without a
-- way, why not.
function ns.FollowedWay()
    if not following then
        return nil
    end
    return following, current and current.followed, current and current.followStatus
end

function ns.StopFollowing()
    following = nil
    ns.UpdateNearestFlightPath()
end

function ns.SetupNearestFlightPath()
    mapDrawing = ns.CreateMapDrawing(1)
    hooksecurefunc(WorldMapFrame, "OnMapChanged", UpdateRoute)
    mapDrawing.layer:SetScript("OnSizeChanged", UpdateRoute)
    WorldMapFrame:HookScript("OnShow", ns.UpdateNearestFlightPath)
    WorldMapFrame:HookScript("OnHide", StartOrStopTicker)

    -- A click on a flight path reaches the map, which passes it to its click handlers first.
    if WorldMapFrame.AddCanvasClickHandler then
        WorldMapFrame:AddCanvasClickHandler(function(_, button)
            return FollowHoveredPin(button)
        end)
    end

    -- The flight path icons, the game's own and Flight Hub's, are made from the game's
    -- flight point pin: pins made from now on get the hook from it, those made before here.
    if FlightPointPinMixin and FlightPointPinMixin.OnMouseEnter and FlightPointPinMixin.OnMouseLeave then
        hooksecurefunc(FlightPointPinMixin, "OnMouseEnter", OnPinEnter)
        hooksecurefunc(FlightPointPinMixin, "OnMouseLeave", OnPinLeave)
        for _, template in ipairs({ "FlightPointPinTemplate", "FlightHubFlightPointPinTemplate" }) do
            for pin in WorldMapFrame:EnumeratePinsByTemplate(template) do
                hooksecurefunc(pin, "OnMouseEnter", OnPinEnter)
                hooksecurefunc(pin, "OnMouseLeave", OnPinLeave)
            end
        end
    end
end
