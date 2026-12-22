local _, ns = ...
local L = ns.L

-- Drawing roads on the zone maps, as the base for finding the nearest flight path along the
-- roads. /flighthub road draw turns drawing on and off. While it is on, a click on a zone map adds
-- a point and a line from the point before; a click on a point already there joins the road
-- to it, which makes a junction. Points in neighbouring zones are shown too, so a road is
-- joined across a zone border by clicking its point there. /flighthub road record draws a road
-- where the player walks instead (see Recording below).
--
-- The roads are kept in FlightHubDB.roads as a network:
--   nodes    = points by id, { m = map ID, x, y } (x and y are the zone map coordinates / 100)
--   edges    = list of { a, b }, the node ids at the two ends of a line
--   nextNode = id for the next point

local SNAP_PIXELS = 8       -- a click this close to a point on the screen joins it
local SNAP_YARDS = 15       -- a click this close to a point in the world joins it
local DRAG_PIXELS = 4       -- the mouse must move this far with the button down to drag a point
local MAX_UNDO = 100        -- changes Undo can take back
local LINE_THICKNESS = 3
local POINT_SIZE = 7
local JUNCTION_SIZE = 10
local FOLD_BUTTON_SIZE = 16
local LINE_COLOR = { 0.80, 0.05, 0.05 }
local POINT_COLOR = { 0.55, 0.0, 0.0 }
local CURRENT_COLOR = { 0.05, 0.65, 0.05 }

local RECORD_BEND_YARDS = 10  -- while recording, a point is added where the way bends more than this
local RECORD_SAMPLE_YARDS = 3 -- while recording, where the player walks is kept every few yards
local RECORD_JUMP_YARDS = 60  -- moving further than this between two checks ends the road (a portal)
local RECORD_INTERVAL = 0.5   -- seconds between checks of where you are while recording

local drawing = false
local recording = false      -- drawing a road where the player walks (/flighthub road record)
local onRoad = false         -- while recording: walking on a road already drawn
local roadPlace              -- while recording on a road: the nearest place on it
local lastPlayerSpot         -- while recording: where the player was at the last check
local trail = {}             -- while recording: the spots walked since the last point
local currentNode            -- the point the next line starts from, or nil
local history = {}           -- copies of the roads before each change this session, for Undo
local worlds = {}            -- world positions of points, by node id, for this session

local mapDrawing, clickCatcher, box, recordButton
local UpdateRecordButton     -- set below, by the box

-- Goes up by one each time the roads change, so work built on them knows to start over.
ns.roadsVersion = 0

local function Say(text)
    print("Flight Hub: " .. text)
end

function ns.Roads()
    FlightHubDB.roads = FlightHubDB.roads or { nodes = {}, edges = {}, nextNode = 1 }
    return FlightHubDB.roads
end
local Roads = ns.Roads

local function RoadsChanged()
    ns.roadsVersion = ns.roadsVersion + 1
end

local function Round(value)
    return math.floor(value * 10000 + 0.5) / 10000
end

function ns.ShownZoneMapID()
    local mapID = WorldMapFrame:GetMapID()
    local mapInfo = mapID and C_Map.GetMapInfo(mapID)
    return mapInfo and mapInfo.mapType == Enum.UIMapType.Zone and mapID or nil
end
local ShownZoneMapID = ns.ShownZoneMapID

-- Continent and world position in yards of a point on a map: continentID, x, y.
function ns.MapToWorld(mapID, x, y)
    local continentID, worldPos = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(x, y))
    if not (continentID and worldPos) then
        return nil
    end
    local worldX, worldY = worldPos:GetXY()
    return continentID, worldX, worldY
end

-- A world position's place on a map, from 0 to 1 across it, or nil.
function ns.WorldToMap(continentID, worldX, worldY, mapID)
    local _, position = C_Map.GetMapPosFromWorldPos(continentID, CreateVector2D(worldX, worldY), mapID)
    if not position then
        return nil
    end
    return position:GetXY()
end

-- A point's continent and world position: continentID, x, y.
function ns.RoadNodeWorld(id)
    local world = worlds[id]
    if not world then
        local node = Roads().nodes[id]
        world = { ns.MapToWorld(node.m, node.x, node.y) }
        worlds[id] = world
    end
    return world[1], world[2], world[3]
end

-- A point's place on the shown map, also for points on a neighbouring zone's map.
local function NodeOnMap(id, mapID)
    local node = Roads().nodes[id]
    if node.m == mapID then
        return node.x, node.y
    end
    local continentID, worldX, worldY = ns.RoadNodeWorld(id)
    if not continentID then
        return nil
    end
    return ns.WorldToMap(continentID, worldX, worldY, mapID)
end

local drawingLayers = {}

-- A layer of lines, dots and texts on the world map canvas, so it zooms and pans with the
-- map. Places are given from 0 to 1 across the map; sizes in screen pixels. The layer is
-- kept above everything else on the canvas, as the map's own frames there go up to frame
-- levels far above a fixed level; order puts the layers made here above one another.
function ns.CreateMapDrawing(order)
    local canvas = WorldMapFrame:GetCanvas()
    local layer = CreateFrame("Frame", nil, canvas)
    layer:SetAllPoints(canvas)
    drawingLayers[layer] = true

    local function Raise()
        local highest = canvas:GetFrameLevel()
        for _, child in ipairs({ canvas:GetChildren() }) do
            if not drawingLayers[child] and child:IsShown() then
                highest = math.max(highest, child:GetFrameLevel())
            end
        end
        local level = math.min(highest + order, 9999)
        if layer:GetFrameLevel() ~= level then
            layer:SetFrameLevel(level)
        end
    end

    local pools = { lines = {}, dots = {}, labels = {} }
    local counts = {}
    local width, height, pixel = 1, 1, 1

    local function Next(kind, create)
        counts[kind] = (counts[kind] or 0) + 1
        local item = pools[kind][counts[kind]]
        if not item then
            item = create()
            pools[kind][counts[kind]] = item
        end
        item:Show()
        return item
    end

    local drawingObject = { layer = layer }

    -- Hides everything drawn before; call before drawing anew.
    function drawingObject.Begin()
        for _, pool in pairs(pools) do
            for _, item in ipairs(pool) do
                item:Hide()
            end
        end
        wipe(counts)
        Raise()
        width, height = layer:GetSize()
        pixel = UIParent:GetEffectiveScale() / layer:GetEffectiveScale()
    end

    function drawingObject.Line(x1, y1, x2, y2, color, thickness)
        local line = Next("lines", function()
            return layer:CreateLine(nil, "ARTWORK")
        end)
        line:SetColorTexture(color[1], color[2], color[3], 1)
        line:SetThickness(thickness * pixel)
        line:SetStartPoint("TOPLEFT", layer, x1 * width, -y1 * height)
        line:SetEndPoint("TOPLEFT", layer, x2 * width, -y2 * height)
    end

    function drawingObject.Dot(x, y, color, size)
        local dot = Next("dots", function()
            return layer:CreateTexture(nil, "OVERLAY")
        end)
        dot:SetColorTexture(color[1], color[2], color[3], 1)
        dot:SetSize(size * pixel, size * pixel)
        dot:ClearAllPoints()
        dot:SetPoint("CENTER", layer, "TOPLEFT", x * width, -y * height)
    end

    -- A text with a dark outline, so it can be read on any part of the map.
    function drawingObject.Label(x, y, text, color, fontSize, offsetY)
        local label = Next("labels", function()
            return layer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        end)
        label:SetFont(GameFontNormal:GetFont(), fontSize * pixel, "OUTLINE")
        label:SetTextColor(color[1], color[2], color[3])
        label:SetText(text)
        label:ClearAllPoints()
        label:SetPoint("BOTTOM", layer, "TOPLEFT", x * width, -y * height + (offsetY or 0) * pixel)
    end

    -- Screen pixels between two places on the map.
    function drawingObject.Pixels(x1, y1, x2, y2)
        local w, h = layer:GetSize()
        local p = UIParent:GetEffectiveScale() / layer:GetEffectiveScale()
        return math.sqrt(((x1 - x2) * w) ^ 2 + ((y1 - y2) * h) ^ 2) / p
    end

    -- Screen pixels across the whole map, wide and high.
    function drawingObject.PixelScale()
        local w, h = layer:GetSize()
        local p = UIParent:GetEffectiveScale() / layer:GetEffectiveScale()
        return w / p, h / p
    end

    -- The cursor's place on the map, from 0 to 1 across it.
    function drawingObject.Cursor()
        local left, top = layer:GetLeft(), layer:GetTop()
        local w, h = layer:GetSize()
        if not (left and w > 0 and h > 0) then
            return nil
        end
        local scale = layer:GetEffectiveScale()
        local cursorX, cursorY = GetCursorPosition()
        return (cursorX / scale - left) / w, (top - cursorY / scale) / h
    end

    return drawingObject
end

local function IsOnMap(x, y)
    return x and x >= -0.1 and x <= 1.1 and y >= -0.1 and y <= 1.1
end

local function UpdateDrawing()
    mapDrawing.Begin()
    -- While recording, the roads and the box are shown, but clicks only draw while drawing is on.
    local mapID = (drawing or recording) and ShownZoneMapID()
    box:SetShown(mapID and WorldMapFrame:IsShown() and true or false)
    clickCatcher:SetShown(mapID and drawing and true or false)
    if not mapID then
        return
    end

    local roads = Roads()
    -- Places of the points on this map, and how many lines meet at each.
    local places, lineCounts = {}, {}
    for id in pairs(roads.nodes) do
        local x, y = NodeOnMap(id, mapID)
        if IsOnMap(x, y) then
            places[id] = { x, y }
        end
    end
    for _, edge in ipairs(roads.edges) do
        lineCounts[edge.a] = (lineCounts[edge.a] or 0) + 1
        lineCounts[edge.b] = (lineCounts[edge.b] or 0) + 1
        local from, to = places[edge.a], places[edge.b]
        if from and to then
            mapDrawing.Line(from[1], from[2], to[1], to[2], LINE_COLOR, LINE_THICKNESS)
        end
    end
    for id, place in pairs(places) do
        local isCurrent = id == currentNode
        local size = ((lineCounts[id] or 0) > 2 or isCurrent) and JUNCTION_SIZE or POINT_SIZE
        mapDrawing.Dot(place[1], place[2], isCurrent and CURRENT_COLOR or POINT_COLOR, size)
    end
end

-- The point within a few pixels of x, y on the screen, or nil.
local function PointNear(mapID, x, y)
    local nearestID, nearestPixels
    for id in pairs(Roads().nodes) do
        local nodeX, nodeY = NodeOnMap(id, mapID)
        if nodeX then
            local pixels = mapDrawing.Pixels(nodeX, nodeY, x, y)
            if pixels <= SNAP_PIXELS and (not nearestPixels or pixels < nearestPixels) then
                nearestID, nearestPixels = id, pixels
            end
        end
    end
    return nearestID
end

-- The point a click at x, y on the map joins: the nearest within a few pixels on the screen,
-- or else within a few yards in the world.
local function PointAt(mapID, x, y)
    local nearestID = PointNear(mapID, x, y)
    if nearestID then
        return nearestID
    end

    local continentID, clickX, clickY = ns.MapToWorld(mapID, x, y)
    if not continentID then
        return nil
    end
    local nearestYards
    for id in pairs(Roads().nodes) do
        local nodeContinent, nodeX, nodeY = ns.RoadNodeWorld(id)
        if nodeContinent == continentID then
            local yards = math.sqrt((nodeX - clickX) ^ 2 + (nodeY - clickY) ^ 2)
            if yards <= SNAP_YARDS and (not nearestYards or yards < nearestYards) then
                nearestID, nearestYards = id, yards
            end
        end
    end
    return nearestID
end

-- The line within a few pixels of x, y on the screen: its index and the nearest place on it.
local function LineNear(mapID, x, y)
    local scaleX, scaleY = mapDrawing.PixelScale()
    local nearestIndex, nearestPixels, nearestX, nearestY
    for index, edge in ipairs(Roads().edges) do
        local ax, ay = NodeOnMap(edge.a, mapID)
        local bx, by = NodeOnMap(edge.b, mapID)
        if ax and bx then
            -- Worked out in screen pixels, as the map is wider than it is high.
            local dx, dy = (bx - ax) * scaleX, (by - ay) * scaleY
            local lengthSquared = dx * dx + dy * dy
            if lengthSquared > 0 then
                local t = ((x - ax) * scaleX * dx + (y - ay) * scaleY * dy) / lengthSquared
                if t > 0 and t < 1 then
                    local px, py = ax + t * (bx - ax), ay + t * (by - ay)
                    local pixels = mapDrawing.Pixels(px, py, x, y)
                    if pixels <= SNAP_PIXELS and (not nearestPixels or pixels < nearestPixels) then
                        nearestIndex, nearestPixels, nearestX, nearestY = index, pixels, px, py
                    end
                end
            end
        end
    end
    return nearestIndex, nearestX, nearestY
end

local function HasEdge(a, b)
    for _, edge in ipairs(Roads().edges) do
        if (edge.a == a and edge.b == b) or (edge.a == b and edge.b == a) then
            return true
        end
    end
    return false
end

local function IsNodeUsed(id)
    for _, edge in ipairs(Roads().edges) do
        if edge.a == id or edge.b == id then
            return true
        end
    end
    return false
end

-- Keeps a copy of the roads before each change, so Undo can put them back.
local function SaveForUndo()
    local roads = Roads()
    local copy = { nodes = {}, edges = {}, nextNode = roads.nextNode, currentNode = currentNode }
    for id, node in pairs(roads.nodes) do
        copy.nodes[id] = { m = node.m, x = node.x, y = node.y }
    end
    for index, edge in ipairs(roads.edges) do
        copy.edges[index] = { a = edge.a, b = edge.b }
    end
    table.insert(history, copy)
    if #history > MAX_UNDO then
        table.remove(history, 1)
    end
end

local function NewNode(mapID, x, y)
    local roads = Roads()
    local id = roads.nextNode
    roads.nextNode = id + 1
    roads.nodes[id] = { m = mapID, x = Round(x), y = Round(y) }
    return id
end

-- Adds the roads that come with Flight Hub (data/roads.lua) to the drawn roads, as new points
-- beside the ones there. Each point and line is added only once, kept by its key in the saved
-- data, so one that was deleted while drawing does not come back.
function ns.AddRoadsFromFile()
    local data = ns.ROADS_FROM_FILE
    if not data then
        return
    end
    local roads = Roads()
    local addedPoints = FlightHubDB.roadPointsFromFile or {}
    FlightHubDB.roadPointsFromFile = addedPoints
    local addedLines = FlightHubDB.roadLinesFromFile or {}
    FlightHubDB.roadLinesFromFile = addedLines
    local changed = false
    -- The points already drawn, by spot, so a point from the file on the same spot (one the
    -- file was copied from) is joined to it instead of being added twice.
    local bySpot = {}
    local function Spot(mapID, x, y)
        return mapID .. ":" .. Round(x) .. ":" .. Round(y)
    end
    for id, node in pairs(roads.nodes) do
        bySpot[Spot(node.m, node.x, node.y)] = id
    end
    for key, point in pairs(data.points) do
        if not addedPoints[key] then
            local existing = bySpot[Spot(point[1], point[2], point[3])]
            if existing then
                addedPoints[key] = existing
            else
                addedPoints[key] = NewNode(point[1], point[2], point[3])
                changed = true
            end
        end
    end
    -- The lines already drawn, so a line from the file between the same two points is not
    -- added twice.
    local joined = {}
    for _, edge in ipairs(roads.edges) do
        joined[edge.a .. "|" .. edge.b] = true
        joined[edge.b .. "|" .. edge.a] = true
    end
    for _, road in ipairs(data.roads) do
        for index = 2, #road do
            local a, b = road[index - 1], road[index]
            local lineKey = a < b and (a .. "|" .. b) or (b .. "|" .. a)
            if not addedLines[lineKey] then
                addedLines[lineKey] = true
                local nodeA, nodeB = addedPoints[a], addedPoints[b]
                if nodeA and nodeB and roads.nodes[nodeA] and roads.nodes[nodeB]
                        and not joined[nodeA .. "|" .. nodeB] then
                    table.insert(roads.edges, { a = nodeA, b = nodeB })
                    joined[nodeA .. "|" .. nodeB] = true
                    joined[nodeB .. "|" .. nodeA] = true
                    changed = true
                end
            end
        end
    end
    if changed then
        RoadsChanged()
    end
end

local function Changed()
    RoadsChanged()
    UpdateDrawing()
end

-- A click: joins a point, splits a line with a new point, or adds a new point; and draws
-- a line to it from the point before.
local function ClickAt(mapID, x, y)
    local roads = Roads()
    local id = PointAt(mapID, x, y)
    local lineIndex, lineX, lineY
    if not id then
        lineIndex, lineX, lineY = LineNear(mapID, x, y)
    end
    if id and (id == currentNode or (currentNode and HasEdge(currentNode, id))) then
        currentNode = id
        UpdateDrawing()
        return
    end

    SaveForUndo()
    if lineIndex then
        local edge = table.remove(roads.edges, lineIndex)
        id = NewNode(mapID, lineX, lineY)
        table.insert(roads.edges, { a = edge.a, b = id })
        table.insert(roads.edges, { a = id, b = edge.b })
    elseif not id then
        id = NewNode(mapID, x, y)
    end
    if currentNode and currentNode ~= id and not HasEdge(currentNode, id) then
        table.insert(roads.edges, { a = currentNode, b = id })
    end
    currentNode = id
    Changed()
end

local function RemoveNode(id)
    Roads().nodes[id] = nil
    worlds[id] = nil
    if currentNode == id then
        currentNode = nil
    end
end

-- Removes the points among ids that have no line left, but not the one the road goes on from.
local function RemoveLonePoints(ids)
    for _, id in ipairs(ids) do
        if id ~= currentNode and not IsNodeUsed(id) then
            RemoveNode(id)
        end
    end
end

-- A right-click: deletes a point and its lines, or a line; points left without a line go
-- too. Elsewhere it goes back to the map above.
local function RightClickAt(mapID, x, y)
    local roads = Roads()
    local id = PointNear(mapID, x, y)
    if id then
        SaveForUndo()
        local neighbours = {}
        for index = #roads.edges, 1, -1 do
            local edge = roads.edges[index]
            if edge.a == id or edge.b == id then
                table.insert(neighbours, edge.a == id and edge.b or edge.a)
                table.remove(roads.edges, index)
            end
        end
        RemoveNode(id)
        RemoveLonePoints(neighbours)
        Changed()
        return
    end

    local lineIndex = LineNear(mapID, x, y)
    if lineIndex then
        SaveForUndo()
        local edge = table.remove(roads.edges, lineIndex)
        RemoveLonePoints({ edge.a, edge.b })
        Changed()
        return
    end

    WorldMapFrame:NavigateToParentMap()
end

-- Dragging a point: pressing the left button on a point starts it; moving the mouse a few
-- pixels makes it a drag instead of a click.
local press

local function CursorOnShownMap()
    local mapID = ShownZoneMapID()
    local x, y = mapDrawing.Cursor()
    if not (mapID and x) or x < 0 or x > 1 or y < 0 or y > 1 then
        return nil
    end
    return mapID, x, y
end

-- The clicks on the map are taken for drawing, except while Shift is down, when they go to
-- the map so it can be dragged around. A point being dragged keeps the mouse until it is let go.
local function UpdateClickCatcherMouse()
    clickCatcher:EnableMouse(not (IsShiftKeyDown() and not press))
end

local function OnDragUpdate()
    if not press then
        return
    end
    local mapID, x, y = CursorOnShownMap()
    if not mapID then
        return
    end
    if not press.moving then
        if mapDrawing.Pixels(press.x, press.y, x, y) < DRAG_PIXELS then
            return
        end
        press.moving = true
        SaveForUndo()
    end
    -- The point now belongs to the map it is placed on.
    local node = Roads().nodes[press.node]
    node.m, node.x, node.y = mapID, Round(x), Round(y)
    worlds[press.node] = nil
    Changed()
end

local function OnMouseDown(_, button)
    local mapID, x, y = CursorOnShownMap()
    if button ~= "LeftButton" or not mapID then
        return
    end
    local id = PointNear(mapID, x, y)
    press = { node = id, x = x, y = y }
    if id then
        clickCatcher:SetScript("OnUpdate", OnDragUpdate)
    end
end

local function OnMouseUp(_, button)
    local wasPress = press
    press = nil
    clickCatcher:SetScript("OnUpdate", nil)
    local mapID, x, y = CursorOnShownMap()
    if button == "RightButton" then
        if mapID then
            RightClickAt(mapID, x, y)
        else
            WorldMapFrame:NavigateToParentMap()
        end
    elseif button == "LeftButton" and mapID and wasPress and not wasPress.moving then
        ClickAt(mapID, x, y)
    end
    UpdateClickCatcherMouse()
end

local function EndRoad()
    currentNode = nil
    onRoad, roadPlace, lastPlayerSpot, trail = false, nil, nil, {}
    UpdateDrawing()
end

-- Puts the roads back as they were before the last change.
local function Undo()
    local copy = table.remove(history)
    if not copy then
        Say(L.RoadDrawing.ThereIsNothingToUndo)
        return
    end
    local roads = Roads()
    roads.nodes, roads.edges, roads.nextNode = copy.nodes, copy.edges, copy.nextNode
    currentNode = copy.currentNode
    onRoad, roadPlace, trail = false, nil, {}
    wipe(worlds)
    Changed()
end

-- Recording: /flighthub road record draws a road where the player walks. Points are added only
-- where the way bends, so a straight way is one line. Coming within SNAP_YARDS of a road
-- already drawn joins the recorded road to it; while walking along it, no points are added, and
-- leaving it starts the next part from the nearest place on it.

local recorder

-- The zone map the player is on (a cave or a part of a city counts as its zone), or nil.
local function PlayerZoneMap()
    local mapID = C_Map.GetBestMapForUnit("player")
    while mapID do
        local mapInfo = C_Map.GetMapInfo(mapID)
        if not mapInfo or mapInfo.mapType < Enum.UIMapType.Zone then
            return nil
        end
        if mapInfo.mapType == Enum.UIMapType.Zone then
            return mapID
        end
        mapID = mapInfo.parentMapID
    end
    return nil
end

-- The player's zone map and place on it, and continent and world position: mapID, x, y,
-- continentID, worldX, worldY. Nil where no road can be drawn.
local function PlayerSpot()
    local mapID = PlayerZoneMap()
    local position = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    if not position then
        return nil
    end
    local x, y = position:GetXY()
    local continentID, worldX, worldY = ns.MapToWorld(mapID, x, y)
    if not continentID then
        return nil
    end
    return mapID, x, y, continentID, worldX, worldY
end

local function Yards(ax, ay, bx, by)
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

-- The nearest place on the drawn roads within SNAP_YARDS of a world position: a point, or else
-- a place on a line. The point skip and its lines are left out, so the road being recorded
-- does not join itself where it was just drawn. Returns { node = id } or
-- { a = id, b = id, x = worldX, y = worldY }, or nil.
local function RoadPlaceNear(continentID, worldX, worldY, skip)
    local roads = Roads()
    local nearestID, nearestYards
    for id in pairs(roads.nodes) do
        if id ~= skip then
            local nodeContinent, nodeX, nodeY = ns.RoadNodeWorld(id)
            if nodeContinent == continentID then
                local yards = Yards(nodeX, nodeY, worldX, worldY)
                if yards <= SNAP_YARDS and (not nearestYards or yards < nearestYards) then
                    nearestID, nearestYards = id, yards
                end
            end
        end
    end
    if nearestID then
        return { node = nearestID }
    end

    local nearest
    for _, edge in ipairs(roads.edges) do
        if edge.a ~= skip and edge.b ~= skip then
            local continentA, ax, ay = ns.RoadNodeWorld(edge.a)
            local continentB, bx, by = ns.RoadNodeWorld(edge.b)
            if continentA == continentID and continentB == continentID then
                local dx, dy = bx - ax, by - ay
                local lengthSquared = dx * dx + dy * dy
                if lengthSquared > 0 then
                    local t = ((worldX - ax) * dx + (worldY - ay) * dy) / lengthSquared
                    if t > 0 and t < 1 then
                        local px, py = ax + t * dx, ay + t * dy
                        local yards = Yards(px, py, worldX, worldY)
                        if yards <= SNAP_YARDS and (not nearestYards or yards < nearestYards) then
                            nearestYards = yards
                            nearest = { a = edge.a, b = edge.b, x = px, y = py }
                        end
                    end
                end
            end
        end
    end
    return nearest
end

-- The point at a place on the roads, splitting its line with a new point on the player's map
-- when it is not a point already. Nil if the line is gone.
local function NodeAtRoadPlace(place, mapID, continentID)
    local roads = Roads()
    if place.node then
        return roads.nodes[place.node] and place.node or nil
    end
    for index, edge in ipairs(roads.edges) do
        if edge.a == place.a and edge.b == place.b then
            local x, y = ns.WorldToMap(continentID, place.x, place.y, mapID)
            if not x then
                return nil
            end
            table.remove(roads.edges, index)
            local id = NewNode(mapID, x, y)
            table.insert(roads.edges, { a = edge.a, b = id })
            table.insert(roads.edges, { a = id, b = edge.b })
            return id
        end
    end
    return nil
end

-- The distance in yards from a world position to the line from a to b.
local function LineYards(px, py, ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    local lengthSquared = dx * dx + dy * dy
    local t = 0
    if lengthSquared > 0 then
        t = math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / lengthSquared))
    end
    return Yards(px, py, ax + t * dx, ay + t * dy)
end

-- Adds points at the bends of the way walked since the last point, so every place walked is
-- within RECORD_BEND_YARDS of the lines. The way goes on to toX, toY. A straight way gets no
-- points. Returns true when points were added.
local function AddBends(continentID, toX, toY)
    local added = false
    while currentNode and #trail > 0 do
        local nodeContinent, nodeX, nodeY = ns.RoadNodeWorld(currentNode)
        if nodeContinent ~= continentID then
            break
        end
        local bend, bendYards = nil, RECORD_BEND_YARDS
        for index, spot in ipairs(trail) do
            local yards = LineYards(spot.worldX, spot.worldY, nodeX, nodeY, toX, toY)
            if yards > bendYards then
                bend, bendYards = index, yards
            end
        end
        if not bend then
            break
        end
        SaveForUndo()
        local spot = trail[bend]
        local id = NewNode(spot.mapID, spot.x, spot.y)
        table.insert(Roads().edges, { a = currentNode, b = id })
        currentNode = id
        for _ = 1, bend do
            table.remove(trail, 1)
        end
        added = true
    end
    return added
end

-- Ends the road being recorded, so the next point starts a new one. The way walked since the
-- last point is finished with a point where it ends. A lone first point that got no line is
-- removed.
local function EndRecordedRoad()
    local last = trail[#trail]
    if currentNode and last then
        AddBends(last.continentID, last.worldX, last.worldY)
        local nodeContinent, nodeX, nodeY = ns.RoadNodeWorld(currentNode)
        if nodeContinent == last.continentID
                and Yards(nodeX, nodeY, last.worldX, last.worldY) >= RECORD_SAMPLE_YARDS then
            SaveForUndo()
            local id = NewNode(last.mapID, last.x, last.y)
            table.insert(Roads().edges, { a = currentNode, b = id })
            currentNode = id
        end
        Changed()
    end
    local lone = currentNode
    currentNode = nil
    trail = {}
    onRoad, roadPlace, lastPlayerSpot = false, nil, nil
    if lone and not IsNodeUsed(lone) then
        RemoveNode(lone)
        Changed()
    end
end

local function RecordStep()
    if UnitOnTaxi("player") or UnitIsDeadOrGhost("player") or IsInInstance() or IsFlying() then
        if currentNode or onRoad or lastPlayerSpot then
            EndRecordedRoad()
            UpdateDrawing()
        end
        return
    end
    local mapID, x, y, continentID, worldX, worldY = PlayerSpot()
    if not mapID then
        return
    end

    -- A jump (a portal, a hearthstone, another continent) ends the road where it was before.
    local last = lastPlayerSpot
    if last and (last[1] ~= continentID or Yards(last[2], last[3], worldX, worldY) > RECORD_JUMP_YARDS) then
        EndRecordedRoad()
    end
    lastPlayerSpot = { continentID, worldX, worldY }

    local place = RoadPlaceNear(continentID, worldX, worldY, currentNode)

    if onRoad then
        if place then
            roadPlace = place
            return
        end
        -- Leaving the road: the new road starts from the nearest place on it.
        local leaveFrom = roadPlace
        onRoad, roadPlace, trail = false, nil, {}
        if leaveFrom then
            if not leaveFrom.node then
                SaveForUndo()
            end
            currentNode = NodeAtRoadPlace(leaveFrom, mapID, continentID)
            if currentNode then
                Changed()
                return
            end
        end
    elseif place then
        -- Coming onto a road: the recorded road is joined to it, with its bends on the way there.
        if currentNode then
            local placeX, placeY = place.x, place.y
            if place.node then
                local _
                _, placeX, placeY = ns.RoadNodeWorld(place.node)
            end
            AddBends(continentID, placeX, placeY)
            SaveForUndo()
            local id = NodeAtRoadPlace(place, mapID, continentID)
            if id and id ~= currentNode and not HasEdge(currentNode, id) then
                table.insert(Roads().edges, { a = currentNode, b = id })
            end
            currentNode = nil
            Changed()
        end
        trail = {}
        onRoad, roadPlace = true, place
        return
    end

    if not currentNode then
        SaveForUndo()
        currentNode = NewNode(mapID, x, y)
        trail = {}
        Changed()
        return
    end
    -- The way walked is kept as spots a few yards apart; points are added only where it bends.
    local previous = trail[#trail]
    local fromX, fromY
    if previous then
        fromX, fromY = previous.worldX, previous.worldY
    else
        local _
        _, fromX, fromY = ns.RoadNodeWorld(currentNode)
    end
    if Yards(fromX, fromY, worldX, worldY) < RECORD_SAMPLE_YARDS then
        return
    end
    table.insert(trail, { mapID = mapID, x = x, y = y, continentID = continentID, worldX = worldX, worldY = worldY })
    if AddBends(continentID, worldX, worldY) then
        Changed()
    end
end

-- Turns recording the way the player walks as a road on or off.
function ns.SetRoadRecording(on)
    if not mapDrawing then
        Say(L.RoadDrawing.WorldMapIsNotReady)
        return
    end
    if recording == on then
        return
    end
    recording = on
    EndRecordedRoad()
    if not recorder then
        recorder = CreateFrame("Frame")
        local elapsed = 0
        recorder:SetScript("OnUpdate", function(_, seconds)
            elapsed = elapsed + seconds
            if elapsed >= RECORD_INTERVAL then
                elapsed = 0
                RecordStep()
            end
        end)
    end
    recorder:SetShown(recording)
    UpdateRecordButton()
    if recording then
        ns.PlaceRoadDrawingBox()
        Say(L.RoadDrawing.RecordingRoadWhereYouWalk)
        RecordStep()
    else
        Say(L.RoadDrawing.StoppedRecordingRoadRoadsAre)
    end
    UpdateDrawing()
end

-- The Record button shows a red circle, and a square while a road is recorded.
function UpdateRecordButton()
    if recordButton then
        recordButton.circle:SetShown(not recording)
        recordButton.square:SetShown(recording)
        recordButton.label = recording and L.RoadDrawing.StopRecording or L.RoadDrawing.Record
        if GameTooltip:IsOwned(recordButton) then
            recordButton:GetScript("OnEnter")(recordButton)
        end
    end
end

------------------------------------------------------------------------------------------------
-- Icon buttons in the road drawing box, flat in the box's parchment colours. The icons are
-- drawn with coloured squares and lines, so they need no picture files.
------------------------------------------------------------------------------------------------

local ICON_BUTTON_WIDTH = 28
local ICON_BUTTON_HEIGHT = 22
local ICON_SIZE = 14
local ICON_COLOUR = { 0.15, 0.12, 0.08 }
local RECORD_COLOUR = { 0.78, 0.08, 0.08 }

-- A button with room for an icon in the middle. Its text (button.label) is shown in a tooltip.
local function CreateIconButton(parent, label, onClick)
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(ICON_BUTTON_WIDTH, ICON_BUTTON_HEIGHT)
    button:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    button:SetBackdropColor(0.86, 0.80, 0.66, 1)
    button:SetBackdropBorderColor(0.45, 0.38, 0.25, 1)
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetPoint("TOPLEFT", 1, -1)
    highlight:SetPoint("BOTTOMRIGHT", -1, 1)
    highlight:SetColorTexture(1, 1, 1, 0.3)

    button.icon = CreateFrame("Frame", nil, button)
    button.icon:SetSize(ICON_SIZE, ICON_SIZE)
    button.icon:SetPoint("CENTER")
    -- The icon moves a little while the button is held down, like a pressed button.
    button:SetScript("OnMouseDown", function()
        button.icon:SetPoint("CENTER", 1, -1)
    end)
    button:SetScript("OnMouseUp", function()
        button.icon:SetPoint("CENTER")
    end)

    button.label = label
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(self.label)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return button
end

-- A filled rectangle in the icon, centred at (x, y) from the icon's centre.
local function AddRectangle(icon, width, height, x, y, colour)
    local texture = icon:CreateTexture(nil, "ARTWORK")
    texture:SetSize(width, height)
    texture:SetPoint("CENTER", x, y)
    texture:SetColorTexture(colour[1], colour[2], colour[3], 1)
    return texture
end

-- Lines through the points in turn, each point { x, y } from the icon's top left, y downwards.
local function AddLines(icon, points)
    for i = 1, #points - 1 do
        local line = icon:CreateLine(nil, "ARTWORK")
        line:SetThickness(2)
        line:SetColorTexture(ICON_COLOUR[1], ICON_COLOUR[2], ICON_COLOUR[3], 1)
        line:SetStartPoint("TOPLEFT", icon, points[i][1], -points[i][2])
        line:SetEndPoint("TOPLEFT", icon, points[i + 1][1], -points[i + 1][2])
    end
end

-- Stop: a square.
local function DrawStop(icon)
    return AddRectangle(icon, 10, 10, 0, 0, ICON_COLOUR)
end

-- Done: a tick.
local function DrawTick(icon)
    AddLines(icon, { { 2, 7 }, { 6, 11 }, { 12, 3 } })
end

-- Record: a red circle, cut round with a mask where the game has masks.
local function DrawRecord(icon)
    local circle = AddRectangle(icon, 11, 11, 0, 0, RECORD_COLOUR)
    if icon.CreateMaskTexture then
        local mask = icon:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(circle)
        circle:AddMaskTexture(mask)
    end
    return circle
end

-- Undo: an arrow bending back to the left, with its head at the left end.
local function DrawUndo(icon)
    -- Up the right side, half a circle over the top, and down the left side.
    local points = { { 13, 13 } }
    for step = 0, 6 do
        local angle = math.pi * step / 6
        table.insert(points, { 8 + 5 * math.cos(angle), 9 - 5 * math.sin(angle) })
    end
    table.insert(points, { 3, 12 })
    AddLines(icon, points)
    -- The arrow head points down at the left end.
    AddLines(icon, { { 0, 9 }, { 3, 12 }, { 6, 9 } })
end

local function ShowBoxTooltip()
    GameTooltip:SetOwner(box, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L.Common.DrawRoads)
    GameTooltip:AddLine(L.RoadDrawing.ClickMapToAddPoint, 1, 1, 1, true)
    GameTooltip:AddLine(L.RoadDrawing.DragPointToMoveIt, 1, 1, 1, true)
    GameTooltip:AddLine(L.RoadDrawing.RightClickPointOrLine,
        1, 1, 1, true)
    GameTooltip:AddLine(L.RoadDrawing.EndRoadStopsRoadSo,
        1, 1, 1, true)
    GameTooltip:AddLine(L.RoadDrawing.HoldDownShiftAndDrag, 1, 1, 1, true)
    GameTooltip:AddLine(L.RoadDrawing.RecordDrawsRoadWhereYou, 1, 1, 1, true)
    GameTooltip:AddLine(L.RoadDrawing.ShiftAndDragThisBox, 1, 1, 1)
    GameTooltip:Show()
end

local function CreateBox()
    local container = WorldMapFrame.ScrollContainer
    -- Not a part of the map, so the map cannot set its layer; shown and hidden with the map.
    box = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    -- Above the Map options box (map_toggles.lua, + 1000) and its checkboxes, when they overlap.
    box:SetFrameLevel(container:GetFrameLevel() + 1010)
    box:EnableMouse(true)
    ns.StyleMapBox(box)

    local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetTextColor(0.1, 0.1, 0.1)
    title:SetText(L.Common.DrawRoads)
    title:SetPoint("TOPLEFT", box, "TOPLEFT", 10, -9)

    -- End road: a tick. Undo: an arrow back. Stop drawing: Stop. Record: a red circle, and
    -- Stop while recording. Each button's text is in its tooltip.
    local endButton = CreateIconButton(box, L.RoadDrawing.EndRoad, EndRoad)
    endButton:SetPoint("TOPLEFT", title, "BOTTOMLEFT", -2, -5)
    DrawTick(endButton.icon)

    local undoButton = CreateIconButton(box, L.RoadDrawing.Undo, Undo)
    undoButton:SetPoint("LEFT", endButton, "RIGHT", 4, 0)
    DrawUndo(undoButton.icon)

    -- Stops both drawing by hand and recording.
    local stopButton = CreateIconButton(box, L.RoadDrawing.StopDrawing, function()
        ns.SetRoadRecording(false)
        ns.SetRoadDrawing(false)
    end)
    stopButton:SetPoint("LEFT", undoButton, "RIGHT", 4, 0)
    DrawStop(stopButton.icon)

    -- Starts and stops recording a road where you walk; its icon follows (UpdateRecordButton).
    recordButton = CreateIconButton(box, L.RoadDrawing.Record, function()
        ns.SetRoadRecording(not recording)
    end)
    recordButton:SetPoint("LEFT", stopButton, "RIGHT", 4, 0)
    recordButton.circle = DrawRecord(recordButton.icon)
    recordButton.square = DrawStop(recordButton.icon)
    UpdateRecordButton()

    -- The button in the top right corner folds the box up to its title line, so it is not
    -- in the way of drawing, and out again.
    local fullWidth = math.max(title:GetStringWidth() + 20 + FOLD_BUTTON_SIZE,
        8 + endButton:GetWidth() + 4 + undoButton:GetWidth() + 4 + stopButton:GetWidth() + 4
            + recordButton:GetWidth() + 10)
    local fullHeight = 9 + title:GetStringHeight() + 5 + ICON_BUTTON_HEIGHT + 8
    local fold = CreateFrame("Button", nil, box)
    fold:SetSize(FOLD_BUTTON_SIZE, FOLD_BUTTON_SIZE)
    fold:SetPoint("TOPRIGHT", box, "TOPRIGHT", -6, -6)
    fold:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")

    local function Layout()
        local collapsed = FlightHubDB.roadDrawingBoxCollapsed
        endButton:SetShown(not collapsed)
        undoButton:SetShown(not collapsed)
        stopButton:SetShown(not collapsed)
        recordButton:SetShown(not collapsed)
        local sign = collapsed and "Plus" or "Minus"
        fold:SetNormalTexture("Interface\\Buttons\\UI-" .. sign .. "Button-Up")
        fold:SetPushedTexture("Interface\\Buttons\\UI-" .. sign .. "Button-Down")
        if collapsed then
            box:SetSize(10 + title:GetStringWidth() + 6 + FOLD_BUTTON_SIZE + 6, FOLD_BUTTON_SIZE + 12)
        else
            box:SetSize(fullWidth, fullHeight)
        end
        -- Placed again so a box folded out near an edge stays whole on the screen.
        if ns.PlaceRoadDrawingBox then
            ns.PlaceRoadDrawingBox()
        end
    end

    fold:SetScript("OnClick", function()
        FlightHubDB.roadDrawingBoxCollapsed = not FlightHubDB.roadDrawingBoxCollapsed
        Layout()
    end)
    fold:SetScript("OnEnter", function()
        GameTooltip:SetOwner(box, "ANCHOR_RIGHT")
        GameTooltip:AddLine(FlightHubDB.roadDrawingBoxCollapsed and L.Common.UnfoldBox or L.Common.FoldBoxUp)
        GameTooltip:Show()
    end)
    fold:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    Layout()

    box:SetScript("OnEnter", ShowBoxTooltip)
    box:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    -- It starts in the bottom left corner, above the box of checkboxes (map_toggles.lua).
    ns.PlaceRoadDrawingBox = ns.MakeMovableOnMap(box, "roadDrawingBoxPlace", function(frame, mapContainer)
        frame:SetPoint("BOTTOMLEFT", mapContainer, "BOTTOMLEFT", 8, 8 + ForeverMapToggles.GetHeight() + 4)
    end, { box })
    box:Hide()
end

function ns.SetupRoadDrawing()
    mapDrawing = ns.CreateMapDrawing(2)

    -- Takes the clicks on the map while drawing, so the map does not open another map
    -- or a pin. The mouse wheel still zooms, as this frame does not take it.
    local container = WorldMapFrame.ScrollContainer
    clickCatcher = CreateFrame("Frame", nil, container)
    clickCatcher:SetAllPoints(container)
    clickCatcher:SetFrameLevel(container:GetFrameLevel() + 900)
    clickCatcher:EnableMouse(true)
    clickCatcher:SetScript("OnMouseDown", OnMouseDown)
    clickCatcher:SetScript("OnMouseUp", OnMouseUp)
    clickCatcher:Hide()

    -- While Shift is down, the clicks go to the map itself, so a zoomed-in map can be dragged
    -- around. A map drag started with Shift goes on when Shift is let go, as the map keeps the
    -- mouse until the button is let go.
    clickCatcher:RegisterEvent("MODIFIER_STATE_CHANGED")
    clickCatcher:SetScript("OnEvent", UpdateClickCatcherMouse)

    CreateBox()

    hooksecurefunc(WorldMapFrame, "OnMapChanged", UpdateDrawing)
    WorldMapFrame:HookScript("OnShow", UpdateDrawing)
    WorldMapFrame:HookScript("OnHide", function()
        box:Hide()
    end)
    mapDrawing.layer:SetScript("OnSizeChanged", UpdateDrawing)
end

-- Turns drawing roads on or off.
function ns.SetRoadDrawing(on)
    if not mapDrawing then
        Say(L.RoadDrawing.WorldMapIsNotReady)
        return
    end
    if drawing == on then
        return
    end
    drawing = on
    -- While recording, the road being recorded goes on.
    if not recording then
        currentNode = nil
    end
    if drawing then
        ns.PlaceRoadDrawingBox()
        Say(L.RoadDrawing.DrawingRoadsOpenZoneMap)
    else
        Say(L.RoadDrawing.StoppedDrawingRoadsTheyAre)
    end
    UpdateDrawing()
    -- The Draw roads checkbox in the box on the map follows.
    ForeverMapToggles.Update()
end

function ns.IsRoadDrawing()
    return drawing
end

function ns.HandleRoadCommand(text)
    local command = (text or ""):lower():match("^%s*(%S*)")
    if command == "start" then
        ns.SetRoadDrawing(true)
    elseif command == "stop" then
        ns.SetRoadDrawing(false)
    elseif command == "draw" then
        ns.SetRoadDrawing(not drawing)
    elseif command == "record" then
        ns.SetRoadRecording(not recording)
    else
        Say(L.RoadDrawing.RoadCommandsFlighthubRoadStart)
    end
end
