-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.text.TextLineMetrics: the measures of a line of a TextField, in pixels.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/text/TextLineMetrics.html
local number = AVMValues.number

local init

function init(this, x, width, height, ascent, descent, leading)
    this.x, this.width, this.height = number(x), number(width), number(height)
    this.ascent, this.descent, this.leading = number(ascent), number(descent), number(leading)
end

Bridge.TextLineMetrics = {
    slots = {
        x = { "Number", 0 }, width = { "Number", 0 }, height = { "Number", 0 },
        ascent = { "Number", 0 }, descent = { "Number", 0 }, leading = { "Number", 0 },
    },
    init = init,
}
