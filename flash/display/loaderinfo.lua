-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.LoaderInfo: what is known of a file that was loaded, and who tells that it came.
-- There is one for each Loader, in its `__info`, and one for the movie that the program opened.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/LoaderInfo.html
LoaderInfo = {}

local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL

local display, events = AVMNatives.package("flash.display"), AVMNatives.package("flash.events")

local newInfo

-- The LoaderInfo of the main timeline of `movie`, that no script loaded. `parameters` is an object
-- of ActionScript.
function LoaderInfo.ofRoot(movie, url, parameters)
    local info = newInfo()
    info.url, info.loaderURL = url, url
    info.applicationDomain = ApplicationDomain.of(movie.domain)
    info.parameters = parameters
    -- a known bug: these are the right and the bottom sides, not the size (see Movie:size), and
    -- they are only the same when the box of the file starts at 0, 0
    info.width, info.height = movie.file.bounds[3], movie.file.bounds[4]
    return info
end

-- The LoaderInfo of a Loader, the same for all of its loads: listeners are added only once.
function LoaderInfo.of(loader)
    local info = rawget(loader, "__info")
    if not info then
        info = newInfo()
        info.loader = loader
        info.parameters = AVMClass.construct(AVMNatives.Object)
        rawset(loader, "__info", info)
    end
    return info
end

function newInfo()
    local info = AVMClass.construct(display.LoaderInfo)
    info.uncaughtErrorEvents = AVMClass.construct(events.EventDispatcher)
    info.sharedEvents = AVMClass.construct(events.EventDispatcher)
    return info
end

Bridge.LoaderInfo = {
    slots = {
        -- the file
        url = { "String", NULL }, loaderURL = { "String", NULL }, contentType = { "String", NULL },
        bytesLoaded = { "uint", 0 }, bytesTotal = { "uint", 0 }, bytes = { "object", NULL },
        swfVersion = { "uint", 43 }, actionScriptVersion = { "uint", 3 },
        width = { "int", 0 }, height = { "int", 0 }, frameRate = { "Number", 24 },
        -- what came out of it
        loader = { "object", NULL }, content = { "object", NULL },
        applicationDomain = { "object", NULL }, parameters = { "object", NULL },
        sharedEvents = { "object", NULL }, uncaughtErrorEvents = { "object", NULL },
        -- who can touch what: everybody can
        childAllowsParent = { "Boolean", true }, parentAllowsChild = { "Boolean", true },
        sameDomain = { "Boolean", true }, isURLInaccessible = { "Boolean", false },
    },
}
