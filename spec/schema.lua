-- Code generated from spec/schema_define.lua
-- DO NOT EDIT!

local orm = require "orm"
local tointeger = math.tointeger
local rawget = rawget
local tostring = tostring
local sformat = string.format

local number = setmetatable({
    type = "number",
}, {
    __tostring = function()
        return "schema_number"
    end,
})

local integer = setmetatable({
    type = "integer",
}, {
    __tostring = function()
        return "schema_integer"
    end,
})

local string = setmetatable({
    type = "string",
}, {
    __tostring = function()
        return "schema_string"
    end,
})

local boolean = setmetatable({
    type = "boolean",
}, {
    __tostring = function()
        return "schema_boolean"
    end,
})

local function _parse_k_tp(k, need_tp)
    if need_tp == integer then
        local nk = tointeger(k)
        if tointeger(k) == nil then
            error(sformat("not equal k type. need integer, real: %s, k: %s, need_tp: %s", type(k), tostring(k), tostring(need_tp)))
        end
        return nk
    elseif need_tp == string then
        return tostring(k)
    end
    error(sformat("not support need_tp type: %s, k: %s", tostring(need_tp), tostring(k)))
end

local function _check_k_tp(k, need_tp)
    if need_tp == integer then
        if (type(k) ~= "number") or (tointeger(k) == nil) then
            error(sformat("not equal k type. need integer, real: %s, k: %s, need_tp: %s", type(k), tostring(k), tostring(need_tp)))
        end
        return
    elseif need_tp == string then
        if type(k) ~= "string" then
            error(sformat("not equal k type. need string, real: %s, k: %s, need_tp: %s", type(k), tostring(k), tostring(need_tp)))
        end
        return
    end
    error(sformat("not support need_tp type: %s, k: %s", tostring(need_tp), tostring(k)))
end

local function _check_v_tp(v, need_tp)
    if need_tp == integer then
        if (type(v) ~= "number") or (tointeger(v) == nil) then
            error(sformat("not equal v type. need integer, real: %s, v: %s, need_tp: %s", type(v), tostring(v), tostring(need_tp)))
        end
        return
    elseif need_tp == number then
        if type(v) ~= "number" then
            error(sformat("not equal v type. need number, real: %s, v: %s, need_tp: %s", type(v), tostring(v), tostring(need_tp)))
        end
        return
    elseif need_tp == string then
        if type(v) ~= "string" then
            error(sformat("not equal v type. need string, real: %s, v: %s, need_tp: %s", type(v), tostring(v), tostring(need_tp)))
        end
        return
    elseif need_tp == boolean then
        if type(v) ~= "boolean" then
            error(sformat("not equal v type. need boolean, real: %s, v: %s, need_tp: %s", type(v), tostring(v), tostring(need_tp)))
        end
        return
    end
    if v ~= need_tp then
        error(sformat("not equal v type. need_tp: %s, v: %s", tostring(need_tp), tostring(v)))
    end
end

local function parse_k_func(need_tp)
    return function(self, k)
        return _parse_k_tp(k, need_tp)
    end
end

local function check_k_func(need_tp)
    return function(self, k)
        _check_k_tp(k, need_tp)
    end
end

local function check_kv_func(k_need_tp, v_need_tp)
    return function(self, k, v)
        _check_k_tp(k, k_need_tp)
        _check_v_tp(v, v_need_tp)
    end
end

local function parse_k(self, k)
    local fields = rawget(self, "_fields")
    local schema = fields and fields[k]
    if not schema then
        error(sformat("not exist key: %s", tostring(k)))
    end
    return k
end

local function check_k(self, k)
    local fields = rawget(self, "_fields")
    local schema = fields and fields[k]
    if not schema then
        error(sformat("not exist key: %s", tostring(k)))
    end
end

local function check_kv(self, k, v)
    local fields = rawget(self, "_fields")
    local schema = fields and fields[k]
    if not schema then
        error(sformat("not exist key: %s", tostring(k)))
    end

    _check_v_tp(v, schema)
end

local _S = {}
local _F = {}
_S["AddressBook"] = { type = "struct", _fields = {} }
_S["map_integer_Person"] = { type = "map" }
_S["IntKeyStringValue"] = { type = "struct", _fields = {} }
_S["Person"] = { type = "struct", _fields = {} }
_S["map_integer_string"] = { type = "map" }
_S["arr_PhoneNumber"] = { type = "array" }
_S["map_string_integer"] = { type = "map" }
_S["map_string_PhoneNumber"] = { type = "map" }
_S["PhoneNumber"] = { type = "struct", _fields = {} }
_S["bag"] = { type = "struct", _fields = {} }
_S["map_integer_resource"] = { type = "map" }
_S["mail"] = { type = "struct", _fields = {} }
_S["map_string_string"] = { type = "map" }
_S["mail_attach"] = { type = "struct", _fields = {} }
_S["mail_role"] = { type = "struct", _fields = {} }
_S["resource"] = { type = "struct", _fields = {} }
_S["role"] = { type = "struct", _fields = {} }
_S["role_bag"] = { type = "struct", _fields = {} }
_S["map_integer_bag"] = { type = "map" }
_S["role_mail"] = { type = "struct", _fields = {} }
_S["map_integer_mail"] = { type = "map" }
_S["role_modules"] = { type = "struct", _fields = {} }
_S["str2str"] = { type = "struct", _fields = {} }

setmetatable(_S["map_integer_Person"], {
    __tostring = function()
        return "schema_map_integer_Person"
    end,
    __index = function(t, k)
        return _S["Person"]
    end,
})
_S["map_integer_Person"]._value_schema = _S["Person"]
_S["map_integer_Person"]._parse_k = parse_k_func(integer)
_S["map_integer_Person"]._check_k = check_k_func(integer)
_S["map_integer_Person"]._check_kv = check_kv_func(integer, _S["Person"])
_S["map_integer_Person"].new = function(init)
    return orm.new(_S["map_integer_Person"], init)
end

setmetatable(_S["AddressBook"], {
    __tostring = function()
        return "schema_AddressBook"
    end,
})
_S["AddressBook"]._fields["person"] = _S["map_integer_Person"]
_S["AddressBook"]._parse_k = parse_k
_S["AddressBook"]._check_k = check_k
_S["AddressBook"]._check_kv = check_kv
_S["AddressBook"].new = function(init)
    return orm.new(_S["AddressBook"], init)
end
_F["AddressBook"] = {"person"}
_S["AddressBook"].fields = function()
    return _F["AddressBook"]
end

setmetatable(_S["IntKeyStringValue"], {
    __tostring = function()
        return "schema_IntKeyStringValue"
    end,
})
_S["IntKeyStringValue"]._fields["key"] = integer
_S["IntKeyStringValue"]._fields["value"] = string
_S["IntKeyStringValue"]._parse_k = parse_k
_S["IntKeyStringValue"]._check_k = check_k
_S["IntKeyStringValue"]._check_kv = check_kv
_S["IntKeyStringValue"].new = function(init)
    return orm.new(_S["IntKeyStringValue"], init)
end
_F["IntKeyStringValue"] = {"key","value"}
_S["IntKeyStringValue"].fields = function()
    return _F["IntKeyStringValue"]
end

setmetatable(_S["map_integer_string"], {
    __tostring = function()
        return "schema_map_integer_string"
    end,
    __index = function(t, k)
        return string
    end,
})
_S["map_integer_string"]._value_schema = string
_S["map_integer_string"]._parse_k = parse_k_func(integer)
_S["map_integer_string"]._check_k = check_k_func(integer)
_S["map_integer_string"]._check_kv = check_kv_func(integer, string)
_S["map_integer_string"].new = function(init)
    return orm.new(_S["map_integer_string"], init)
end

setmetatable(_S["arr_PhoneNumber"], {
    __tostring = function()
        return "schema_arr_PhoneNumber"
    end,
    __index = function(t, k)
        return _S["PhoneNumber"]
    end,
})
_S["arr_PhoneNumber"]._value_schema = _S["PhoneNumber"]
_S["arr_PhoneNumber"]._parse_k = parse_k_func(integer)
_S["arr_PhoneNumber"]._check_k = check_k_func(integer)
_S["arr_PhoneNumber"]._check_kv = check_kv_func(integer, _S["PhoneNumber"])
_S["arr_PhoneNumber"].new = function(init)
    return orm.new(_S["arr_PhoneNumber"], init)
end

setmetatable(_S["map_string_integer"], {
    __tostring = function()
        return "schema_map_string_integer"
    end,
    __index = function(t, k)
        return integer
    end,
})
_S["map_string_integer"]._value_schema = integer
_S["map_string_integer"]._parse_k = parse_k_func(string)
_S["map_string_integer"]._check_k = check_k_func(string)
_S["map_string_integer"]._check_kv = check_kv_func(string, integer)
_S["map_string_integer"].new = function(init)
    return orm.new(_S["map_string_integer"], init)
end

setmetatable(_S["map_string_PhoneNumber"], {
    __tostring = function()
        return "schema_map_string_PhoneNumber"
    end,
    __index = function(t, k)
        return _S["PhoneNumber"]
    end,
})
_S["map_string_PhoneNumber"]._value_schema = _S["PhoneNumber"]
_S["map_string_PhoneNumber"]._parse_k = parse_k_func(string)
_S["map_string_PhoneNumber"]._check_k = check_k_func(string)
_S["map_string_PhoneNumber"]._check_kv = check_kv_func(string, _S["PhoneNumber"])
_S["map_string_PhoneNumber"].new = function(init)
    return orm.new(_S["map_string_PhoneNumber"], init)
end

setmetatable(_S["Person"], {
    __tostring = function()
        return "schema_Person"
    end,
})
_S["Person"]._fields["i2s"] = _S["map_integer_string"]
_S["Person"]._fields["id"] = integer
_S["Person"]._fields["name"] = string
_S["Person"]._fields["onephone"] = _S["PhoneNumber"]
_S["Person"]._fields["phone"] = _S["arr_PhoneNumber"]
_S["Person"]._fields["phonemap"] = _S["map_string_integer"]
_S["Person"]._fields["phonemapkv"] = _S["map_string_PhoneNumber"]
_S["Person"]._parse_k = parse_k
_S["Person"]._check_k = check_k
_S["Person"]._check_kv = check_kv
_S["Person"].new = function(init)
    return orm.new(_S["Person"], init)
end
_F["Person"] = {"i2s","id","name","onephone","phone","phonemap","phonemapkv"}
_S["Person"].fields = function()
    return _F["Person"]
end

setmetatable(_S["PhoneNumber"], {
    __tostring = function()
        return "schema_PhoneNumber"
    end,
})
_S["PhoneNumber"]._fields["number"] = string
_S["PhoneNumber"]._fields["type"] = integer
_S["PhoneNumber"]._parse_k = parse_k
_S["PhoneNumber"]._check_k = check_k
_S["PhoneNumber"]._check_kv = check_kv
_S["PhoneNumber"].new = function(init)
    return orm.new(_S["PhoneNumber"], init)
end
_F["PhoneNumber"] = {"number","type"}
_S["PhoneNumber"].fields = function()
    return _F["PhoneNumber"]
end

setmetatable(_S["map_integer_resource"], {
    __tostring = function()
        return "schema_map_integer_resource"
    end,
    __index = function(t, k)
        return _S["resource"]
    end,
})
_S["map_integer_resource"]._value_schema = _S["resource"]
_S["map_integer_resource"]._parse_k = parse_k_func(integer)
_S["map_integer_resource"]._check_k = check_k_func(integer)
_S["map_integer_resource"]._check_kv = check_kv_func(integer, _S["resource"])
_S["map_integer_resource"].new = function(init)
    return orm.new(_S["map_integer_resource"], init)
end

setmetatable(_S["bag"], {
    __tostring = function()
        return "schema_bag"
    end,
})
_S["bag"]._fields["res"] = _S["map_integer_resource"]
_S["bag"]._fields["res_type"] = integer
_S["bag"]._parse_k = parse_k
_S["bag"]._check_k = check_k
_S["bag"]._check_kv = check_kv
_S["bag"].new = function(init)
    return orm.new(_S["bag"], init)
end
_F["bag"] = {"res","res_type"}
_S["bag"].fields = function()
    return _F["bag"]
end

setmetatable(_S["map_string_string"], {
    __tostring = function()
        return "schema_map_string_string"
    end,
    __index = function(t, k)
        return string
    end,
})
_S["map_string_string"]._value_schema = string
_S["map_string_string"]._parse_k = parse_k_func(string)
_S["map_string_string"]._check_k = check_k_func(string)
_S["map_string_string"]._check_kv = check_kv_func(string, string)
_S["map_string_string"].new = function(init)
    return orm.new(_S["map_string_string"], init)
end

setmetatable(_S["mail"], {
    __tostring = function()
        return "schema_mail"
    end,
})
_S["mail"]._fields["attach"] = _S["mail_attach"]
_S["mail"]._fields["cfg_id"] = integer
_S["mail"]._fields["detail"] = _S["map_string_string"]
_S["mail"]._fields["mail_id"] = integer
_S["mail"]._fields["send_role"] = _S["mail_role"]
_S["mail"]._fields["send_time"] = integer
_S["mail"]._fields["title"] = _S["map_string_string"]
_S["mail"]._parse_k = parse_k
_S["mail"]._check_k = check_k
_S["mail"]._check_kv = check_kv
_S["mail"].new = function(init)
    return orm.new(_S["mail"], init)
end
_F["mail"] = {"attach","cfg_id","detail","mail_id","send_role","send_time","title"}
_S["mail"].fields = function()
    return _F["mail"]
end

setmetatable(_S["mail_attach"], {
    __tostring = function()
        return "schema_mail_attach"
    end,
})
_S["mail_attach"]._fields["res_id"] = integer
_S["mail_attach"]._fields["res_size"] = integer
_S["mail_attach"]._fields["res_type"] = integer
_S["mail_attach"]._parse_k = parse_k
_S["mail_attach"]._check_k = check_k
_S["mail_attach"]._check_kv = check_kv
_S["mail_attach"].new = function(init)
    return orm.new(_S["mail_attach"], init)
end
_F["mail_attach"] = {"res_id","res_size","res_type"}
_S["mail_attach"].fields = function()
    return _F["mail_attach"]
end

setmetatable(_S["mail_role"], {
    __tostring = function()
        return "schema_mail_role"
    end,
})
_S["mail_role"]._fields["name"] = string
_S["mail_role"]._fields["rid"] = integer
_S["mail_role"]._parse_k = parse_k
_S["mail_role"]._check_k = check_k
_S["mail_role"]._check_kv = check_kv
_S["mail_role"].new = function(init)
    return orm.new(_S["mail_role"], init)
end
_F["mail_role"] = {"name","rid"}
_S["mail_role"].fields = function()
    return _F["mail_role"]
end

setmetatable(_S["resource"], {
    __tostring = function()
        return "schema_resource"
    end,
})
_S["resource"]._fields["res_id"] = integer
_S["resource"]._fields["res_size"] = integer
_S["resource"]._parse_k = parse_k
_S["resource"]._check_k = check_k
_S["resource"]._check_kv = check_kv
_S["resource"].new = function(init)
    return orm.new(_S["resource"], init)
end
_F["resource"] = {"res_id","res_size"}
_S["resource"].fields = function()
    return _F["resource"]
end

setmetatable(_S["role"], {
    __tostring = function()
        return "schema_role"
    end,
})
_S["role"]._fields["_version"] = integer
_S["role"]._fields["account"] = string
_S["role"]._fields["create_time"] = integer
_S["role"]._fields["last_login_time"] = integer
_S["role"]._fields["modules"] = _S["role_modules"]
_S["role"]._fields["name"] = string
_S["role"]._fields["rid"] = integer
_S["role"]._parse_k = parse_k
_S["role"]._check_k = check_k
_S["role"]._check_kv = check_kv
_S["role"].new = function(init)
    return orm.new(_S["role"], init)
end
_F["role"] = {"_version","account","create_time","last_login_time","modules","name","rid"}
_S["role"].fields = function()
    return _F["role"]
end

setmetatable(_S["map_integer_bag"], {
    __tostring = function()
        return "schema_map_integer_bag"
    end,
    __index = function(t, k)
        return _S["bag"]
    end,
})
_S["map_integer_bag"]._value_schema = _S["bag"]
_S["map_integer_bag"]._parse_k = parse_k_func(integer)
_S["map_integer_bag"]._check_k = check_k_func(integer)
_S["map_integer_bag"]._check_kv = check_kv_func(integer, _S["bag"])
_S["map_integer_bag"].new = function(init)
    return orm.new(_S["map_integer_bag"], init)
end

setmetatable(_S["role_bag"], {
    __tostring = function()
        return "schema_role_bag"
    end,
})
_S["role_bag"]._fields["bags"] = _S["map_integer_bag"]
_S["role_bag"]._parse_k = parse_k
_S["role_bag"]._check_k = check_k
_S["role_bag"]._check_kv = check_kv
_S["role_bag"].new = function(init)
    return orm.new(_S["role_bag"], init)
end
_F["role_bag"] = {"bags"}
_S["role_bag"].fields = function()
    return _F["role_bag"]
end

setmetatable(_S["map_integer_mail"], {
    __tostring = function()
        return "schema_map_integer_mail"
    end,
    __index = function(t, k)
        return _S["mail"]
    end,
})
_S["map_integer_mail"]._value_schema = _S["mail"]
_S["map_integer_mail"]._parse_k = parse_k_func(integer)
_S["map_integer_mail"]._check_k = check_k_func(integer)
_S["map_integer_mail"]._check_kv = check_kv_func(integer, _S["mail"])
_S["map_integer_mail"].new = function(init)
    return orm.new(_S["map_integer_mail"], init)
end

setmetatable(_S["role_mail"], {
    __tostring = function()
        return "schema_role_mail"
    end,
})
_S["role_mail"]._fields["_version"] = integer
_S["role_mail"]._fields["mails"] = _S["map_integer_mail"]
_S["role_mail"]._parse_k = parse_k
_S["role_mail"]._check_k = check_k
_S["role_mail"]._check_kv = check_kv
_S["role_mail"].new = function(init)
    return orm.new(_S["role_mail"], init)
end
_F["role_mail"] = {"_version","mails"}
_S["role_mail"].fields = function()
    return _F["role_mail"]
end

setmetatable(_S["role_modules"], {
    __tostring = function()
        return "schema_role_modules"
    end,
})
_S["role_modules"]._fields["bag"] = _S["role_bag"]
_S["role_modules"]._fields["mail"] = _S["role_mail"]
_S["role_modules"]._parse_k = parse_k
_S["role_modules"]._check_k = check_k
_S["role_modules"]._check_kv = check_kv
_S["role_modules"].new = function(init)
    return orm.new(_S["role_modules"], init)
end
_F["role_modules"] = {"bag","mail"}
_S["role_modules"].fields = function()
    return _F["role_modules"]
end

setmetatable(_S["str2str"], {
    __tostring = function()
        return "schema_str2str"
    end,
})
_S["str2str"]._fields["key"] = string
_S["str2str"]._fields["value"] = string
_S["str2str"]._parse_k = parse_k
_S["str2str"]._check_k = check_k
_S["str2str"]._check_kv = check_kv
_S["str2str"].new = function(init)
    return orm.new(_S["str2str"], init)
end
_F["str2str"] = {"key","value"}
_S["str2str"].fields = function()
    return _F["str2str"]
end

return {
    AddressBook = _S["AddressBook"],
    map_integer_Person = _S["map_integer_Person"],
    IntKeyStringValue = _S["IntKeyStringValue"],
    Person = _S["Person"],
    map_integer_string = _S["map_integer_string"],
    arr_PhoneNumber = _S["arr_PhoneNumber"],
    map_string_integer = _S["map_string_integer"],
    map_string_PhoneNumber = _S["map_string_PhoneNumber"],
    PhoneNumber = _S["PhoneNumber"],
    bag = _S["bag"],
    map_integer_resource = _S["map_integer_resource"],
    mail = _S["mail"],
    map_string_string = _S["map_string_string"],
    mail_attach = _S["mail_attach"],
    mail_role = _S["mail_role"],
    resource = _S["resource"],
    role = _S["role"],
    role_bag = _S["role_bag"],
    map_integer_bag = _S["map_integer_bag"],
    role_mail = _S["role_mail"],
    map_integer_mail = _S["map_integer_mail"],
    role_modules = _S["role_modules"],
    str2str = _S["str2str"],
}
