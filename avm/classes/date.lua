-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Date of ActionScript: milliseconds since 1970 in `__time`, and its parts in the time of the
-- computer or in UTC. NaN is a date that could not be read.
--
-- The parts of a moment go around as a list:
--   { year, month (from 0), day, hours, minutes, seconds, milliseconds, day of the week }
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Date.html
local text, number, floor = AVMValues.text, AVMValues.number, math.floor

local NAN = 0 / 0

local MS_PER_SECOND, MS_PER_MINUTE, MS_PER_HOUR, MS_PER_DAY = 1000, 60000, 3600000, 86400000

local DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local MONTHS = {
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
}

-- The place of each part in a list of parts.
local YEAR, MONTH, DATE, HOURS, MINUTES, SECONDS, MILLISECONDS, WEEKDAY = 1, 2, 3, 4, 5, 6, 7, 8

-- What a part is called in the methods: getFullYear, setFullYear...
local PARTS = {
    FullYear = YEAR, Month = MONTH, Date = DATE, Hours = HOURS, Minutes = MINUTES,
    Seconds = SECONDS, Milliseconds = MILLISECONDS,
}

local methods, getters, setters, statics = {}, {}, {}, {}

local init, call, addPart, now, partsOfArguments, partsAt, timeOf, daysFrom, offsetAt
local parse, readDay, readNamedDay, formatted, weekdayName, monthName

-- new Date(), new Date(milliseconds), new Date("text") or new Date(year, month, day, hours...)
function init(this, first, ...)
    if first == nil then
        this.__time = now()
        return
    end
    if select("#", ...) == 0 then
        if type(first) == "string" then
            this.__time = parse(first)
        elseif AVMValues.isObject(first) then
            this.__time = first.__time or number(first)
        else
            this.__time = number(first)
        end
        return
    end

    local parts = partsOfArguments(first, ...)
    if parts[YEAR] >= 0 and parts[YEAR] < 100 then
        parts[YEAR] = parts[YEAR] + 1900 -- 99 is 1999
    end
    this.__time = timeOf(parts, false)
end

-- Date() without `new` is the text of now, whatever its arguments.
function call(class)
    return text(AVMClass.construct(class))
end

function methods.getTime(this)
    return this.__time
end

methods.valueOf = methods.getTime
getters.time = methods.getTime

function methods.setTime(this, time)
    this.__time = number(time)
    return this.__time
end

setters.time = methods.setTime

-- In minutes, and positive to the west of Greenwich: 180 in Brasília.
function methods.getTimezoneOffset(this)
    return -offsetAt(this.__time) / MS_PER_MINUTE
end

getters.timezoneOffset = methods.getTimezoneOffset

function methods.getDay(this)
    return partsAt(this.__time, false)[WEEKDAY]
end

function methods.getUTCDay(this)
    return partsAt(this.__time, true)[WEEKDAY]
end

getters.day, getters.dayUTC = methods.getDay, methods.getUTCDay

-- "Wed Jan 31 10:00:00 GMT-0300 2024"
function methods.toString(this)
    local offset = offsetAt(this.__time) / MS_PER_MINUTE
    local sign = offset < 0 and "-" or "+"
    offset = math.abs(offset)
    local zone = ("GMT%s%02d%02d"):format(sign, floor(offset / 60), offset % 60)
    return formatted(this, false, "%s %s %d %02d:%02d:%02d " .. zone .. " %d")
end

function methods.toUTCString(this)
    return formatted(this, true, "%s %s %d %02d:%02d:%02d %d UTC")
end

function methods.toDateString(this)
    local parts = partsAt(this.__time, false)
    return ("%s %s %d %d"):format(weekdayName(parts), monthName(parts), parts[DATE], parts[YEAR])
end

function methods.toTimeString(this)
    local parts = partsAt(this.__time, false)
    return ("%02d:%02d:%02d"):format(parts[HOURS], parts[MINUTES], parts[SECONDS])
end

methods.toLocaleDateString = methods.toDateString
methods.toLocaleString = methods.toString

function methods.toLocaleTimeString(this)
    local parts = partsAt(this.__time, false)
    local hour = parts[HOURS] % 12
    if hour == 0 then
        hour = 12
    end
    local half = parts[HOURS] < 12 and "AM" or "PM"
    return ("%02d:%02d:%02d %s"):format(hour, parts[MINUTES], parts[SECONDS], half)
end

function statics.UTC(_, ...)
    return timeOf(partsOfArguments(...), true)
end

function statics.parse(_, value)
    return parse(text(value))
end

-- Adds what there is for one part: getHours(), setHours(h, m...) and hours, or the same in UTC,
-- getUTCHours(), setUTCHours(h, m...) and hoursUTC. The two functions are made here, for each part.
function addPart(name, index, isUTC)
    local function get(this)
        return partsAt(this.__time, isUTC)[index]
    end

    -- the arguments after the first are the parts after this one
    local function set(this, ...)
        local parts = partsAt(this.__time, isUTC)
        for i = 1, select("#", ...) do
            parts[index + i - 1] = number((select(i, ...)))
        end
        this.__time = timeOf(parts, isUTC)
        return this.__time
    end

    local suffix, property = name, name:sub(1, 1):lower() .. name:sub(2)
    if isUTC then
        suffix, property = "UTC" .. name, property .. "UTC"
    end
    methods["get" .. suffix], getters[property] = get, get
    methods["set" .. suffix], setters[property] = set, set
end

-- Milliseconds since 1970 now.
function now()
    return floor(System.wallTime() * 1000)
end

-- The parts that a script gave as arguments. The ones it left out are 0, and the day is 1.
function partsOfArguments(...)
    local parts = { ... }
    for i = 1, 7 do
        if parts[i] ~= nil then
            parts[i] = number(parts[i])
        else
            parts[i] = i == DATE and 1 or 0
        end
    end
    return parts
end

-- The parts of a moment. The year, month and day are civil_from_days of
-- http://howardhinnant.github.io/date_algorithms.html, that counts in eras of 400 years (146097
-- days) and years that start in March, so that the day that comes and goes is the last one.
function partsAt(time, isUTC)
    if time ~= time then
        return { NAN, NAN, NAN, NAN, NAN, NAN, NAN, NAN }
    end
    if not isUTC then
        time = time + offsetAt(time)
    end
    local days, rest = floor(time / MS_PER_DAY), time % MS_PER_DAY

    -- the day in its era, and the year from that
    local shifted = days + 719468 -- from 0000-03-01 to 1970-01-01
    local era = floor(shifted / 146097)
    local dayOfEra = shifted - era * 146097
    local yearOfEra = floor((dayOfEra - floor(dayOfEra / 1460) + floor(dayOfEra / 36524)
        - floor(dayOfEra / 146096)) / 365)
    local dayOfYear = dayOfEra
        - (365 * yearOfEra + floor(yearOfEra / 4) - floor(yearOfEra / 100))

    -- from March to our months
    local shiftedMonth = floor((5 * dayOfYear + 2) / 153)
    local day = dayOfYear - floor((153 * shiftedMonth + 2) / 5) + 1
    local month = (shiftedMonth + 2) % 12
    local year = yearOfEra + era * 400 + (month <= 1 and 1 or 0)

    -- 1970 started on a Thursday
    local weekday = (days + 4) % 7
    return {
        year, month, day,
        floor(rest / MS_PER_HOUR),
        floor(rest / MS_PER_MINUTE) % 60,
        floor(rest / MS_PER_SECOND) % 60,
        rest % MS_PER_SECOND,
        weekday,
    }
end

-- The moment of some parts, that can be out of their range: day 0 is the last of the month before.
function timeOf(parts, isUTC)
    local time = daysFrom(parts[YEAR], parts[MONTH], 1) * MS_PER_DAY
        + (parts[DATE] - 1) * MS_PER_DAY
        + parts[HOURS] * MS_PER_HOUR
        + parts[MINUTES] * MS_PER_MINUTE
        + parts[SECONDS] * MS_PER_SECOND
        + parts[MILLISECONDS]
    if not isUTC then
        -- offsetAt wants the moment in UTC, which is not known yet. The local time taken as UTC is
        -- a few hours off, which gives an offset good enough to come close to the moment, and the
        -- offset there is the right one, even near a change to summer time.
        time = time - offsetAt(time - offsetAt(time))
    end
    return time
end

-- Days from 1970 to a day of the Gregorian calendar. The month (from 0) can be out of the year.
-- days_from_civil of http://howardhinnant.github.io/date_algorithms.html
function daysFrom(year, month, day)
    year = year + floor(month / 12)
    month = month % 12 + 1
    if month <= 2 then
        year = year - 1
    end
    local era = floor(year / 400)
    local yearOfEra = year - era * 400
    local dayOfYear = floor((153 * ((month + 9) % 12) + 2) / 5) + day - 1
    local dayOfEra = yearOfEra * 365 + floor(yearOfEra / 4) - floor(yearOfEra / 100) + dayOfYear
    return era * 146097 + dayOfEra - 719468
end

-- How far the computer's time is ahead of UTC at a moment, in milliseconds. 0 for the moments that
-- os.date does not take.
function offsetAt(time)
    if time ~= time then
        return 0
    end
    local seconds = floor(time / MS_PER_SECOND)
    local ok, there = pcall(os.date, "*t", seconds)
    if not ok or not there then
        return 0
    end
    local days = daysFrom(there.year, there.month - 1, there.day)
    local localSeconds = days * 86400 + there.hour * 3600 + there.min * 60 + there.sec
    return (localSeconds - seconds) * MS_PER_SECOND
end

-- "2024-01-31T10:00:00", "2024/01/31 10:00:00", "Wed Jan 31 10:00:00 GMT-0300 2024" and the like.
-- NaN for what is none of them.
function parse(value)
    local year, month, day, rest = readDay(value)
    if not year then
        return NAN
    end

    -- 10:00, 10:00:30 or 10:00:30 PM
    local hours, minutes, seconds = rest:match("(%d%d?):(%d%d):?(%d*)")
    local parts = {
        tonumber(year), month, tonumber(day), tonumber(hours) or 0, tonumber(minutes) or 0,
        tonumber(seconds) or 0, 0,
    }
    if rest:find("PM", 1, true) and parts[HOURS] < 12 then
        parts[HOURS] = parts[HOURS] + 12
    end

    -- the zone it is in: GMT-0300, UTC, or the one of the computer
    local sign, zoneHours, zoneMinutes = rest:match("GMT([+-])(%d%d):?(%d%d)")
    if sign then
        local offset = (tonumber(zoneHours) * 60 + tonumber(zoneMinutes)) * MS_PER_MINUTE
        if sign == "-" then
            offset = -offset
        end
        return timeOf(parts, true) - offset
    end
    local isUTC = rest:find("Z$") ~= nil or rest:find("UTC", 1, true) ~= nil
    return timeOf(parts, isUTC)
end

-- The year, the month from 0, the day, and the text where the time is; nil when there is no day.
function readDay(value)
    local year, month, day, rest = value:match("(%d%d%d%d)[-/](%d%d?)[-/](%d%d?)(.*)")
    if not year then
        month, day, year, rest = value:match("(%d%d?)/(%d%d?)/(%d%d%d%d)(.*)")
    end
    if year then
        return year, tonumber(month) - 1, day, rest
    end
    return readNamedDay(value)
end

-- The same for a month by its name: "Wed Jan 31 ... 2024", where the year can be at the end.
function readNamedDay(value)
    local month = nil
    for i, name in ipairs(MONTHS) do
        if value:find(name, 1, true) then
            month = i - 1
        end
    end
    local year = value:match("%d%d%d%d$") or value:match("%s(%d%d%d%d)")
    local day = value:match("%a%s+(%d%d?)%f[%D]")
    if not month or not year or not day then
        return nil
    end
    return year, month, day, value
end

-- `template` takes the names of the day and of the month, the day, the time and the year.
function formatted(date, isUTC, template)
    if date.__time ~= date.__time then
        return "Invalid Date"
    end
    local parts = partsAt(date.__time, isUTC)
    return template:format(weekdayName(parts), monthName(parts), parts[DATE], parts[HOURS],
        parts[MINUTES], parts[SECONDS], parts[YEAR])
end

function weekdayName(parts)
    return DAYS[parts[WEEKDAY] + 1]
end

function monthName(parts)
    return MONTHS[parts[MONTH] + 1]
end

for name, index in pairs(PARTS) do
    addPart(name, index, false)
    addPart(name, index, true)
end

AVMNatives.define({
    name = "Date",
    isDate = true,
    init = init,
    call = call,
    methods = methods,
    getters = getters,
    setters = setters,
    statics = statics,
})
