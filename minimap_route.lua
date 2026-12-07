local _, ns = ...

-- The way to the flight path being followed (road_route.lua) as a line on the minimap, in
-- the way's own colour. It is worked out from the player's position and the minimap's zoom,
-- and cut off at the edge of the minimap; it turns with the minimap when Rotate Minimap is on.

local UPDATE_SECONDS = 0.05
local THICKNESS = 3

-- The yards across the minimap at each zoom level, outdoors and indoors. The game does not
-- give them; these are the sizes the game's own minimap uses.
local OUTDOOR_YARDS = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 }
local INDOOR_YARDS = { [0] = 300, 240, 180, 120, 80, 50 }

local layer
local lines = {}
local sinceUpdate = 0

-- Shortens a line to the part inside a circle of the given radius around 0, 0, or returns
-- nothing when none of it is inside.
local function ClipToCircle(x1, y1, x2, y2, radius)
    local dx, dy = x2 - x1, y2 - y1
    local a = dx * dx + dy * dy
    local b = 2 * (x1 * dx + y1 * dy)
    local c = x1 * x1 + y1 * y1 - radius * radius
    if a == 0 then
        return nil
    end
    local discriminant = b * b - 4 * a * c
    if discriminant <= 0 then
        return nil
    end
    local root = math.sqrt(discriminant)
    local first = math.max((-b - root) / (2 * a), 0)
    local last = math.min((-b + root) / (2 * a), 1)
    if first >= last then
        return nil
    end
    return x1 + first * dx, y1 + first * dy, x1 + last * dx, y1 + last * dy
end

local function HideLines(from)
    for i = from, #lines do
        lines[i]:Hide()
    end
end

local function Update()
    local following, followed = ns.FollowedWay()
    if not (following and followed and FlightHubDB.followMinimapRoute) or UnitOnTaxi("player") then
        layer:Hide()
        return
    end
    layer:Show()

    local mapID, _, playerX, playerY = ns.PlayerPosition()
    local zoomYards = (IsIndoors() and INDOOR_YARDS or OUTDOOR_YARDS)[Minimap:GetZoom()]
    local width = Minimap:GetWidth()
    if not (mapID and zoomYards and width > 0) then
        HideLines(1)
        return
    end
    local pixelsPerYard = width / zoomYards
    local radius = width / 2
    local square = GetMinimapShape and GetMinimapShape() == "SQUARE"
    local facing = GetCVar("rotateMinimap") == "1" and GetPlayerFacing()
    local cosine, sine = facing and math.cos(facing), facing and math.sin(facing)

    -- A world point's place on the minimap in pixels from its centre, right and up.
    local function OnMinimap(worldX, worldY)
        local east, south = ns.EastSouth(mapID, worldX - playerX, worldY - playerY)
        if not east then
            return nil
        end
        local x, y = east * pixelsPerYard, -south * pixelsPerYard
        if facing then
            -- The minimap turns so the way the player faces is up.
            x, y = x * cosine + y * sine, -x * sine + y * cosine
        end
        return x, y
    end

    local count = 0
    -- From where the player stands now, as the first point is where the way was worked out.
    local previousX, previousY = 0, 0
    for i = 2, #followed.points do
        local x, y = OnMinimap(followed.points[i][1], followed.points[i][2])
        if not x then
            break
        end
        local startX, startY, endX, endY
        if square then
            -- The square minimap as 0 to 1 both ways, so the map's own clipping can be used.
            startX, startY, endX, endY = ns.ClipToMap(0.5 + previousX / width, 0.5 - previousY / width,
                0.5 + x / width, 0.5 - y / width)
            if startX then
                startX, startY = (startX - 0.5) * width, (0.5 - startY) * width
                endX, endY = (endX - 0.5) * width, (0.5 - endY) * width
            end
        else
            startX, startY, endX, endY = ClipToCircle(previousX, previousY, x, y, radius)
        end
        if startX then
            count = count + 1
            local line = lines[count]
            if not line then
                line = layer:CreateLine(nil, "OVERLAY")
                lines[count] = line
            end
            local color = followed.color.line
            line:SetColorTexture(color[1], color[2], color[3], 1)
            line:SetThickness(THICKNESS)
            line:SetStartPoint("CENTER", layer, startX, startY)
            line:SetEndPoint("CENTER", layer, endX, endY)
            line:Show()
        end
        previousX, previousY = x, y
    end
    HideLines(count + 1)
end
ns.UpdateMinimapRoute = function()
    if layer then
        Update()
    end
end

function ns.SetupMinimapRoute()
    layer = CreateFrame("Frame", nil, Minimap)
    layer:SetAllPoints(Minimap)
    layer:SetFrameLevel(Minimap:GetFrameLevel() + 5)
    layer:Hide()
    layer:SetScript("OnUpdate", function(_, elapsed)
        sinceUpdate = sinceUpdate + elapsed
        if sinceUpdate >= UPDATE_SECONDS then
            sinceUpdate = 0
            Update()
        end
    end)
end
