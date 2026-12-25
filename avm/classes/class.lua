-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Class of ActionScript: the type of a variable that holds a class, as in `var c:Class = Sprite`.
-- What a class object answers to is in AVMNatives.ClassMembers.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Class.html
AVMNatives.define({
    name = "Class",
    accepts = AVMClass.isClass,
})
