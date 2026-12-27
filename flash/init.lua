-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The API of Flash. flash/bridge.lua lists it all, and each file leaves its class there; at the end
-- they are made. The files of player/ here are the ones that need a class of Flash to load.

require("flash.bridge")
require("flash.constants")
require("flash.unsupported")

-- flash.events
require("flash.events.eventdispatcher")
require("flash.events.event")
require("flash.events.types")

-- flash.utils
require("flash.utils.bytearray")
require("flash.utils.dictionary")
require("flash.utils.timer")
require("flash.utils.functions")

-- flash.system
require("flash.system.applicationdomain")
require("flash.system.securitydomain")
require("flash.system.loadercontext")
require("flash.system.security")
require("flash.system.system")
require("flash.system.capabilities")

-- flash.geom
require("flash.geom.point")
require("flash.geom.rectangle")
require("flash.geom.matrix")
require("flash.geom.vector3d")
require("flash.geom.colortransform")
require("flash.geom.perspectiveprojection")
require("flash.geom.transform")

-- flash.filters
require("flash.filters.bitmapfilter")
require("flash.filters.types")

-- flash.display: a class comes after the one its node extends, and Shape and Sprite after
-- Graphics, whose getter they share
require("flash.display.displayobject")
require("player.display.nodeplace")
require("flash.display.interactiveobject")
require("flash.display.displayobjectcontainer")
require("flash.display.graphics")
require("flash.display.shape")
require("flash.display.bitmap")
require("flash.display.bitmapdata")
require("flash.display.sprite")
require("flash.display.movieclip")
require("flash.display.framelabel")
require("flash.display.scene")
require("flash.display.simplebutton")
require("flash.display.loader")
require("flash.display.loaderinfo")
require("flash.display.stage")
require("player.display.graphicshape")

-- flash.text
require("flash.text.font")
require("flash.text.textformat")
require("flash.text.stylesheet")
require("flash.text.textfield")
require("flash.text.statictext")
require("flash.text.textlinemetrics")

-- flash.media
require("flash.media.soundtransform")
require("flash.media.soundchannel")
require("flash.media.soundmixer")
require("flash.media.sound")

-- flash.net
require("flash.net.urlrequest")
require("flash.net.urlrequestheader")
require("flash.net.urlvariables")
require("flash.net.urlloader")
require("flash.net.socket")
require("flash.net.sharedobject")
require("flash.net.functions")

-- flash.xml
require("flash.xml.xmlnode")
require("flash.xml.xmldocument")

-- flash.ui
require("flash.ui.keyboard")
require("player.input.keycodes")
require("flash.ui.mouse")
require("flash.ui.contextmenu")
require("flash.ui.contextmenuitem")

-- now that every file left its class there, make them
Bridge.connect()
