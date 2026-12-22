local _, ns = ...
local L = ns.L

-- The arrow that shows the way along the roads to the flight path being followed, chosen by
-- clicking a flight path on a zone map (road_route.lua). It stands under the minimap with the
-- flight path's name and the yards along the roads, and points to where the road goes next,
-- not straight at the flight path. Shift and drag moves it; a right-click opens its menu, to
-- lock it, choose the size of the arrow and its text and the background colour, or stop.

-- What the arrow shows under the name when there is no way, by the status of the followed way.
local STATUS_TEXTS = {
    OnAnotherContinent = L.Arrow.OnAnotherContinent,
    NoRoadDrawnNearby = L.RoadRoute.NoRoadDrawnNearby,
    NoRoadDrawnToHere = L.RoadRoute.NoRoadDrawnToHere,
}

local LOOK_AHEAD_YARDS = 40 -- the arrow points at the place this far ahead along the way
-- The player is looked for only this far along the way from its start, which is where the
-- player stood when it was worked out (at most a second ago). Farther on, a winding road can
-- pass close by again, and the arrow would point along that part of it.
local SEARCH_YARDS = 100
local TURN_SPEED = 8        -- how fast the arrow turns towards a new direction (share per second)
local UPDATE_SECONDS = 0.05
local FRAME_WIDTH = 170
local ARROW_SIZE_MIN, ARROW_SIZE_MAX, ARROW_SIZE_DEFAULT = 32, 80, 56
local TEXT_SIZE_MIN, TEXT_SIZE_MAX, TEXT_SIZE_DEFAULT = 8, 24, 10
local BACKGROUND_DEFAULT = { r = 0, g = 0, b = 0, a = 0.5 }

local frame, arrow, nameText, distanceText
local sinceUpdate = 0
local shownAngle -- the arrow's turn now, nil when it is hidden

local function Distance(x1, y1, x2, y2)
    return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2)
end

-- The place LOOK_AHEAD_YARDS ahead along the way from the point on it nearest to x, y.
local function PlaceAhead(points, x, y)
    local bestGap, bestIndex, bestT
    local along = 0
    for i = 1, #points - 1 do
        if along > SEARCH_YARDS then
            break
        end
        local ax, ay, bx, by = points[i][1], points[i][2], points[i + 1][1], points[i + 1][2]
        local dx, dy = bx - ax, by - ay
        local lengthSquared = dx * dx + dy * dy
        local t = 0
        if lengthSquared > 0 then
            t = math.min(math.max(((x - ax) * dx + (y - ay) * dy) / lengthSquared, 0), 1)
        end
        local gap = Distance(x, y, ax + t * dx, ay + t * dy)
        if not bestGap or gap < bestGap then
            bestGap, bestIndex, bestT = gap, i, t
        end
        along = along + math.sqrt(lengthSquared)
    end
    if not bestIndex then
        return nil
    end
    local left = LOOK_AHEAD_YARDS
    local i, t = bestIndex, bestT
    while i < #points do
        local ax, ay, bx, by = points[i][1], points[i][2], points[i + 1][1], points[i + 1][2]
        local length = Distance(ax, ay, bx, by)
        local rest = (1 - t) * length
        if length > 0 and rest >= left then
            local share = t + left / length
            return ax + share * (bx - ax), ay + share * (by - ay)
        end
        left = left - rest
        i, t = i + 1, 0
    end
    return points[#points][1], points[#points][2]
end

-- Turns the arrow towards angle, a share at a time, so it does not jump.
local function TurnTo(angle, elapsed)
    if not shownAngle then
        shownAngle = angle
    else
        local difference = (angle - shownAngle + math.pi) % (2 * math.pi) - math.pi
        shownAngle = shownAngle + difference * math.min(1, elapsed * TURN_SPEED)
    end
    arrow:SetRotation(shownAngle)
end

local function Update(elapsed)
    if not frame then
        return
    end
    local following, followed, status = ns.FollowedWay()
    if not following or not FlightHubDB.followArrow or UnitOnTaxi("player") then
        shownAngle = nil
        frame:Hide()
        return
    end
    frame:Show()
    nameText:SetText(following.name)
    local color = followed and followed.color.text or { 1, 1, 1 }
    nameText:SetTextColor(color[1], color[2], color[3])
    if not followed then
        shownAngle = nil
        arrow:Hide()
        distanceText:SetText(status and STATUS_TEXTS[status] or "")
        return
    end
    distanceText:SetText(L.Arrow.NYards:format(math.floor(followed.yards + 0.5)))

    local mapID, _, x, y = ns.PlayerPosition()
    local facing = GetPlayerFacing()
    local aheadX, aheadY
    if mapID and facing then
        aheadX, aheadY = PlaceAhead(followed.points, x, y)
    end
    local east, south
    if aheadX then
        east, south = ns.EastSouth(mapID, aheadX - x, aheadY - y)
    end
    if not east or (east == 0 and south == 0) then
        shownAngle = nil
        arrow:Hide()
        return
    end
    -- Facing and rotation both turn anticlockwise from north.
    TurnTo(math.atan2(-east, -south) - facing, elapsed or 0)
    arrow:Show()
end
ns.UpdateArrow = Update


-- Its place is kept as its centre from the bottom left corner of the screen.
local function Place()
    frame:ClearAllPoints()
    local place = FlightHubDB.arrowCentre
    if place then
        frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", place.x, place.y)
    else
        frame:SetPoint("TOP", Minimap, "BOTTOM", 0, -8)
    end
end

-- Puts the arrow back under the minimap.
function ns.ResetArrowPlace()
    FlightHubDB.arrowCentre = nil
    if frame then
        Place()
    end
end

local function ArrowSize()
    return FlightHubDB.arrowSize or ARROW_SIZE_DEFAULT
end

local function TextSize()
    return FlightHubDB.arrowTextSize or TEXT_SIZE_DEFAULT
end

local function Background()
    return FlightHubDB.arrowBackground or BACKGROUND_DEFAULT
end

-- Sizes the arrow, the texts and the box around them as chosen.
local function ApplyLook()
    local arrowSize, textSize = ArrowSize(), TextSize()
    arrow:SetSize(arrowSize, arrowSize)
    for _, text in ipairs({ nameText, distanceText }) do
        local font, _, flags = text:GetFont()
        text:SetFont(font, textSize, flags)
    end
    frame:SetSize(FRAME_WIDTH, 2 + arrowSize + 2 * (textSize + 3) + 8)
    local background = Background()
    frame.background:SetColorTexture(background.r, background.g, background.b, background.a)
end

-- A box with the two sliders for the size of the arrow and of its text.
local sizeBox

local function CreateSlider(name, label, top, minimum, maximum, get, set)
    local slider = CreateFrame("Slider", name, sizeBox, "OptionsSliderTemplate")
    slider:SetPoint("TOP", sizeBox, "TOP", 0, top)
    slider:SetWidth(200)
    slider:SetMinMaxValues(minimum, maximum)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    _G[name .. "Low"]:SetText(minimum)
    _G[name .. "High"]:SetText(maximum)
    slider:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        _G[name .. "Text"]:SetText(("%s: %d"):format(label, value))
        set(value)
        ApplyLook()
    end)
    slider.Refresh = function()
        slider:SetValue(get())
        _G[name .. "Text"]:SetText(("%s: %d"):format(label, get()))
    end
    return slider
end

local function OpenSizeBox()
    if not sizeBox then
        sizeBox = CreateFrame("Frame", "FlightHubArrowSizeFrame", UIParent, "BasicFrameTemplateWithInset")
        sizeBox:SetSize(260, 145)
        sizeBox:SetPoint("CENTER")
        sizeBox:SetFrameStrata("DIALOG")
        sizeBox:SetMovable(true)
        sizeBox:EnableMouse(true)
        sizeBox:RegisterForDrag("LeftButton")
        sizeBox:SetScript("OnDragStart", sizeBox.StartMoving)
        sizeBox:SetScript("OnDragStop", sizeBox.StopMovingOrSizing)
        if sizeBox.SetDontSavePosition then
            sizeBox:SetDontSavePosition(true)
        end
        sizeBox.TitleText:SetText(L.Arrow.FlightHubArrow)
        sizeBox.arrowSlider = CreateSlider("FlightHubArrowSizeSlider", L.Arrow.Arrow, -52, ARROW_SIZE_MIN, ARROW_SIZE_MAX,
            ArrowSize, function(value)
                FlightHubDB.arrowSize = value
            end)
        sizeBox.textSlider = CreateSlider("FlightHubArrowTextSizeSlider", L.Arrow.Text, -100, TEXT_SIZE_MIN, TEXT_SIZE_MAX,
            TextSize, function(value)
                FlightHubDB.arrowTextSize = value
            end)
    end
    sizeBox.arrowSlider.Refresh()
    sizeBox.textSlider.Refresh()
    sizeBox:Show()
end

local function SetBackground(r, g, b, a)
    FlightHubDB.arrowBackground = { r = r, g = g, b = b, a = a }
    ApplyLook()
end

-- The game's colour picker, with the opacity of the background. In the picker, opacity 0
-- is solid and 1 is clear.
local function OpenColourPicker()
    local before = Background()
    local function Picked()
        local r, g, b = ColorPickerFrame:GetColorRGB()
        local opacity = ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha()
            or OpacitySliderFrame:GetValue()
        SetBackground(r, g, b, 1 - opacity)
    end
    local function Cancelled()
        SetBackground(before.r, before.g, before.b, before.a)
    end
    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow({
            r = before.r, g = before.g, b = before.b, opacity = 1 - before.a, hasOpacity = true,
            swatchFunc = Picked, opacityFunc = Picked, cancelFunc = Cancelled,
        })
    else
        -- Older clients set the picker up field by field.
        ColorPickerFrame:Hide()
        ColorPickerFrame.func, ColorPickerFrame.opacityFunc, ColorPickerFrame.cancelFunc = Picked, Picked, Cancelled
        ColorPickerFrame.hasOpacity, ColorPickerFrame.opacity = true, 1 - before.a
        ColorPickerFrame:SetColorRGB(before.r, before.g, before.b)
        ShowUIPanel(ColorPickerFrame)
    end
end

local function ShowMenu()
    MenuUtil.CreateContextMenu(frame, function(_, root)
        root:CreateTitle(L.Arrow.FlightHubArrow)
        root:CreateButton(FlightHubDB.arrowLocked and L.Arrow.Unlock or L.Arrow.Lock, function()
            FlightHubDB.arrowLocked = not FlightHubDB.arrowLocked
        end)
        root:CreateDivider()
        root:CreateButton(L.Arrow.Size, OpenSizeBox)
        root:CreateButton(L.Arrow.BackgroundColour, OpenColourPicker)
        root:CreateDivider()
        root:CreateButton(L.Arrow.StopFollowing, ns.StopFollowing)
    end)
end

function ns.SetupArrow()
    frame = CreateFrame("Frame", "FlightHubArrowFrame", UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    -- Its place is kept in FlightHubDB, not by the game.
    if frame.SetDontSavePosition then
        frame:SetDontSavePosition(true)
    end
    frame:Hide()

    frame.background = frame:CreateTexture(nil, "BACKGROUND")
    frame.background:SetAllPoints()

    arrow = frame:CreateTexture(nil, "ARTWORK")
    arrow:SetPoint("TOP", 0, -2)
    arrow:SetTexture("Interface\\Minimap\\MinimapArrow")

    nameText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    nameText:SetPoint("TOP", arrow, "BOTTOM", 0, 2)
    nameText:SetWidth(FRAME_WIDTH - 8)
    nameText:SetWordWrap(false)

    distanceText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    distanceText:SetPoint("TOP", nameText, "BOTTOM", 0, -3)
    ApplyLook()

    -- An earlier version kept a wrong place, under the screen, also after a drag without Shift.
    FlightHubDB.arrowPlace = nil

    local moving = false
    frame:SetScript("OnDragStart", function()
        if IsShiftKeyDown() and not FlightHubDB.arrowLocked then
            GameTooltip:Hide()
            moving = true
            frame:StartMoving()
        end
    end)
    frame:SetScript("OnDragStop", function()
        if not moving then
            return
        end
        moving = false
        frame:StopMovingOrSizing()
        local x, y = frame:GetCenter()
        if x then
            FlightHubDB.arrowCentre = { x = x, y = y }
        end
        Place()
    end)
    frame:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            GameTooltip:Hide()
            ShowMenu()
        end
    end)
    frame:SetScript("OnEnter", function()
        GameTooltip:SetOwner(frame, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Flight Hub")
        GameTooltip:AddLine(L.Arrow.PointsAlongRoadsToFlight, 1, 1, 1, true)
        if not FlightHubDB.arrowLocked then
            GameTooltip:AddLine(L.Arrow.ShiftAndDragToMove, 1, 1, 1, true)
        end
        GameTooltip:AddLine(L.Arrow.RightClickForItsMenu, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    frame:SetScript("OnUpdate", function(_, elapsed)
        sinceUpdate = sinceUpdate + elapsed
        if sinceUpdate >= UPDATE_SECONDS then
            Update(sinceUpdate)
            sinceUpdate = 0
        end
    end)
    Place()
end
