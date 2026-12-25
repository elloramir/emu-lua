-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What the compiler knows of the type of a value, and the code that converts or compares it, with
-- no more checks than that type needs: a number plus a number is a plain +, and only what could be
-- anything goes through the functions of AVMValues.
--
-- A kind is one of those listed in avm/writer.lua ("num", "str", "instance"...), nil when nothing
-- is known. A type is a multiname of the file: { name = "int" }, nil or `*` for any.
AVMTypes = {}

-- Name of a type of the language -> the kind of a value of it.
local KINDS = {
    int = "int", uint = "num", Number = "num", Boolean = "bool", String = "text", Object = "object",
}

local isEmpty, isText, coerceToClass, equalsEmpty

function AVMTypes.isNumber(kind)
    return kind == "num" or kind == "int"
end

-- Whether converting a value of this kind runs no code of a script (a valueOf or a toString).
function AVMTypes.isPrimitive(kind)
    return kind ~= nil and kind ~= "object" and kind ~= "instance"
end

-- Whether calling the type as a function converts to it, int("3"), instead of checking a class.
function AVMTypes.isConversion(multiname)
    return KINDS[multiname.name] ~= nil and multiname.name ~= "Object"
end

-- The kind of a value of the type `multiname`.
function AVMTypes.kindOf(multiname)
    if AVMClass.isAnyType(multiname) then
        return nil
    end
    return KINDS[multiname.name] or "instance"
end

-- The note (see avm/emit/names.lua) of a value of the type `multiname`: only a class says something
-- of the names used on it. This is not AVMClass.isAnyType: a type with an empty name gets a note
-- here, which takes the place of what was known of the value.
function AVMTypes.noteOf(multiname)
    if not multiname or KINDS[multiname.name] or multiname.name == "*" then
        return nil
    end
    return { type = multiname }
end

-- The value of `expression` (of kind `kind`) as one of the type `multiname`, and its new kind.
-- `isAtom` is whether the expression can be written more than once.
function AVMTypes.coerce(writer, expression, kind, isAtom, multiname)
    if AVMClass.isAnyType(multiname) then
        return expression, kind
    end
    local name = multiname.name
    if name == "int" then
        return AVMTypes.intOf(writer, expression, kind), "int"
    elseif name == "uint" then
        return writer:use("uint") .. "(" .. expression .. ")", "num"
    elseif name == "Number" then
        return AVMTypes.numberOf(writer, expression, kind), "num"
    elseif name == "Boolean" then
        return AVMTypes.conditionOf(writer, expression, kind, isAtom), "bool"
    elseif name == "String" then
        if isText(kind) or kind == "null" then
            return expression, kind
        end
        return writer:use("coerceText") .. "(" .. expression .. ")", "text"
    end
    return coerceToClass(writer, expression, kind, isAtom, name)
end

function AVMTypes.numberOf(writer, value, kind)
    if AVMTypes.isNumber(kind) then
        return value
    end
    return writer:use("number") .. "(" .. value .. ")"
end

function AVMTypes.intOf(writer, value, kind)
    if kind == "int" then
        return value
    end
    return writer:use("int") .. "(" .. value .. ")"
end

function AVMTypes.textOf(writer, value, kind)
    if kind == "str" then
        return value
    end
    return writer:use("text") .. "(" .. value .. ")"
end

-- Whether a value counts as true, as a Lua condition that a `not` can go before.
function AVMTypes.conditionOf(writer, value, kind, isAtom)
    if kind == "bool" then
        return "(" .. value .. ")"
    end
    if isEmpty(kind) then
        return "(false)"
    end
    if kind == "instance" then
        return "(" .. value .. " ~= NULL)"
    end

    -- 0, NaN and "" are false. The value is written many times here, so it has to be an atom.
    if isAtom and AVMTypes.isNumber(kind) then
        return ("(%s ~= 0 and %s == %s)"):format(value, value, value)
    end
    if isAtom and kind == "str" then
        return ('(%s ~= "")'):format(value)
    end
    return writer:use("truthy") .. "(" .. value .. ")"
end

-- a == b, for two atoms.
function AVMTypes.equality(writer, a, kindA, b, kindB)
    if isEmpty(kindA) and isEmpty(kindB) then
        return "(true)"
    end
    if isEmpty(kindA) then
        return equalsEmpty(b, kindB)
    end
    if isEmpty(kindB) then
        return equalsEmpty(a, kindA)
    end

    -- two of the same kind compare as in Lua; others convert first
    local areNumbers = AVMTypes.isNumber(kindA) and AVMTypes.isNumber(kindB)
    local areBooleans = kindA == "bool" and kindB == "bool"
    local areTexts = isText(kindA) and isText(kindB)
    if areNumbers or areBooleans or areTexts then
        return ("(%s == %s)"):format(a, b)
    end
    return ("%s(%s, %s)"):format(writer:use("equals"), a, b)
end

-- Pops two values and answers them ready to be compared with < and the like, with what the writer
-- knows of each. They are "x" and "y" when a call had to make them.
function AVMTypes.popOrdered(writer)
    local b, kindB, infoB = writer:pop()
    local a, kindA, infoA = writer:pop()
    local areNumbers = AVMTypes.isNumber(kindA) and AVMTypes.isNumber(kindB)
    if areNumbers or (kindA == "str" and kindB == "str") then
        return a, b, infoA, infoB
    end
    -- next to a number, the other one is compared as a number too
    if AVMTypes.isNumber(kindA) and AVMTypes.isPrimitive(kindB) then
        return a, AVMTypes.numberOf(writer, b, kindB), infoA, infoB
    end
    writer:line("x, y = %s(%s, %s)", writer:use("ordered"), a, b)
    return "x", "y", infoA, infoB
end

function isEmpty(kind)
    return kind == "null" or kind == "undefined"
end

function isText(kind)
    return kind == "str" or kind == "text"
end

-- Any other type is a class: what is undefined becomes null, and the class is not checked.
function coerceToClass(writer, expression, kind, isAtom, name)
    if kind == "undefined" then
        return "NULL", "null"
    end
    local newKind = name == "Object" and "object" or "instance"
    if kind == "object" then
        return expression, newKind
    end
    if kind ~= nil then
        return expression, kind
    end
    if isAtom then
        return ("(%s == nil and NULL or %s)"):format(expression, expression), newKind
    end
    return writer:use("coerceObject") .. "(" .. expression .. ")", newKind
end

-- Whether an atom is null or undefined, which are equal.
function equalsEmpty(value, kind)
    -- "text" is not among these: it can be null
    if AVMTypes.isNumber(kind) or kind == "bool" or kind == "str" then
        return "(false)"
    end
    if kind ~= nil then
        return ("(%s == NULL)"):format(value)
    end
    return ("(%s == nil or %s == NULL)"):format(value, value)
end
