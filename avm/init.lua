-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The ActionScript 3 virtual machine. The way of a method from bytes to a result:
--   swf/abc.lua       reads the structure of the DoABC tag: constants, classes, where code is
--   avm/domain.lua    who defines what: scripts of the files loaded, run when they are needed
--   avm/class.lua     classes and objects: what a method, a getter and a slot are in Lua
--   avm/decoder.lua   bytes -> instructions, with the height of the operand stack before each
--                     (avm/opcodes.lua says what every opcode takes and gives)
--   avm/compiler.lua  instructions -> the source of a Lua function. avm/emit/ translates each one,
--                     avm/unit.lua is the method being compiled and avm/writer.lua its source
--   avm/runtime.lua   what the compiled code calls, with avm/runtime/
--   avm/values.lua    what the values are, and how they convert
--   avm/natives.lua   where the classes written in Lua are kept: those of the language, in
--                     avm/classes/, and those of the player, in flash/
--   avm/report.lua    what is missing, and the errors no script caught
-- Decoding and compiling happen the first time a method is called.
--
-- References: AVM2 Overview (Adobe), https://github.com/adobe/avmplus, and SWF File Format
-- Specification v19, https://open-flash.github.io/mirrors/swf-spec-19.pdf

-- values, classes and what runs them
require("avm.report")
require("avm.values")
require("avm.class")
require("avm.domain")
require("avm.runtime")
require("avm.runtime.properties")
require("avm.runtime.loops")
require("avm.runtime.exceptions")

-- the classes of the language: Object first, all the others extend it
require("avm.natives")
require("avm.classes.object")
require("avm.classes.class")
require("avm.classes.function")
require("avm.classes.namespace")
require("avm.classes.error")
require("avm.classes.number")
require("avm.classes.boolean")
require("avm.classes.math")
require("avm.classes.globals")
require("avm.classes.arraysort")
require("avm.classes.array")
require("avm.classes.string")
require("avm.classes.regexpmatchers")
require("avm.classes.regexpparser")
require("avm.classes.regexp")
require("avm.classes.vector")
require("avm.classes.date")
require("avm.classes.json")
require("avm.classes.xmltext")
require("avm.classes.xml")

-- reading a method
require("avm.opcodes")
require("avm.decoder")

-- writing it in Lua: what every family of instructions uses, then the families
require("avm.emit.code")
require("avm.emit.types")
require("avm.writer")
require("avm.unit")
require("avm.emit.names")
require("avm.emitter")
require("avm.emit.control")
require("avm.emit.stack")
require("avm.emit.scope")
require("avm.emit.property")
require("avm.emit.call")
require("avm.emit.create")
require("avm.emit.convert")
require("avm.emit.operators")
require("avm.emit.iterate")
require("avm.emit.xml")
require("avm.longjumps")
require("avm.compiler")
