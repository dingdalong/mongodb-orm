-- 测试命令 lua tools/gen_schema.lua test/schema.lua test/schema_define.lua

local sformat = string.format
local tconcat = table.concat
local tinsert = table.insert

local output_filename = arg[1]
local input_filename = arg[2]

-- 检查文件名是否提供
if not input_filename then
    input_filename = "schema_define.lua"
end
if not output_filename then
    output_filename = "schema.lua"
end

local function read_file(path)
    local handle = io.open(path, "r")
    local ret = handle:read("*a")
    handle:close()
    return ret
end

local function write_file(path, data, mode)
    local handle = io.open(path, mode)
    handle:write(data)
    handle:close()
end

local s = read_file(input_filename)
local schema_define = load(s)()
print("Loaded schema define from: " .. input_filename)

local function interp(s, tab)
    return (s:gsub("($%b{})", function(w)
        return tab[w:sub(3, -2)] or w
    end))
end

local function sort_pairs(t, f)
    local a = {}
    for n in pairs(t) do
        table.insert(a, n)
    end
    table.sort(a, f)
    local i = 0
    local iter = function()
        i = i + 1
        if a[i] == nil then
            return nil
        else
            return a[i], t[a[i]]
        end
    end
    return iter
end

local head = sformat(
    [[
-- Code generated from %s
-- DO NOT EDIT!

]],
    input_filename
)

local schema_base = [[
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
]]

local defines = {}

local tmpl_message = [[
setmetatable(_S[${name_q}], {
    __tostring = function()
        return "schema_${name}"
    end,
})
${fields_str}
_S[${name_q}]._parse_k = parse_k
_S[${name_q}]._check_k = check_k
_S[${name_q}]._check_kv = check_kv
_S[${name_q}].new = function(init)
    return orm.new(_S[${name_q}], init)
end
_F[${name_q}] = {${fields_list_str}}
_S[${name_q}].fields = function()
    return _F[${name_q}]
end
]]

local tmpl_map = [[
setmetatable(_S[${obj_q}], {
    __tostring = function()
        return "schema_${obj_name}"
    end,
    __index = function(t, k)
        return ${value_ref}
    end,
})
_S[${obj_q}]._value_schema = ${value_ref}
_S[${obj_q}]._parse_k = parse_k_func(${key_ref})
_S[${obj_q}]._check_k = check_k_func(${key_ref})
_S[${obj_q}]._check_kv = check_kv_func(${key_ref}, ${value_ref})
_S[${obj_q}].new = function(init)
    return orm.new(_S[${obj_q}], init)
end
]]

local tmpl_arr = [[
setmetatable(_S[${obj_q}], {
    __tostring = function()
        return "schema_${obj_name}"
    end,
    __index = function(t, k)
        return ${value_ref}
    end,
})
_S[${obj_q}]._value_schema = ${value_ref}
_S[${obj_q}]._parse_k = parse_k_func(integer)
_S[${obj_q}]._check_k = check_k_func(integer)
_S[${obj_q}]._check_kv = check_kv_func(integer, ${value_ref})
_S[${obj_q}].new = function(init)
    return orm.new(_S[${obj_q}], init)
end
]]

local type2name = {
    double = "number",
    number = "number",
    integer = "integer",
    binary = "string",
    string = "string",
    boolean = "boolean",
}

local PRIMITIVE_TYPES = {
    number = true,
    integer = true,
    string = true,
    boolean = true,
}

local function typename(t)
    return type2name[t] or t
end

local function typeref(t)
    local mapped = typename(t)
    if PRIMITIVE_TYPES[mapped] then
        return mapped
    end
    assert(schema_define[mapped] ~= nil, sformat("unknown schema type <%s>", tostring(t)))
    return sformat("_S[%q]", mapped)
end

local function format_export_key(k)
    if type(k) == "string" and k:match("^[%a_][%w_]*$") then
        return k
    end
    return sformat("[%q]", k)
end

local returns = {}
tinsert(returns, "return {")

local bodys = {}
local maps = {}
local arrs = {}
local obj_names = {}
for name, fields in sort_pairs(schema_define) do
    assert(obj_names[name] == nil, sformat("obj name duplicate <%s>", name))
    obj_names[name] = true
    local name_q = sformat("%q", name)
    tinsert(defines, sformat('_S[%s] = { type = "struct", _fields = {} }', name_q))
    tinsert(returns, sformat("    %s = _S[%s],", format_export_key(name), name_q))

    local fields_line = {}
    local fields_list = {}
    for field_name, field in sort_pairs(fields) do
        local tp_name = field.type
        local field_ref
        if tp_name == "map" then
            local key_type = typename(field.key)
            local value_type = typename(field.value)
            assert(key_type == "integer" or key_type == "string", sformat("unsupported map key type <%s.%s>: %s", name, field_name, tostring(field.key)))
            local kv_type = sformat("%s_%s", key_type, value_type)
            local obj_name = sformat("map_%s", kv_type)
            local obj_q = sformat("%q", obj_name)
            if not maps[kv_type] then
                maps[kv_type] = true
                assert(obj_names[obj_name] == nil, sformat("obj name duplicate <%s>", obj_name))
                obj_names[obj_name] = true
                tinsert(bodys, interp(tmpl_map, {
                    obj_name = obj_name,
                    obj_q = obj_q,
                    key_ref = typeref(field.key),
                    value_ref = typeref(field.value),
                }))
                tinsert(defines, sformat('_S[%s] = { type = "map" }', obj_q))
                tinsert(returns, sformat("    %s = _S[%s],", format_export_key(obj_name), obj_q))
            end
            field_ref = sformat("_S[%s]", obj_q)
        elseif tp_name == "array" then
            local item_type = typename(field.item)
            local obj_name = sformat("arr_%s", item_type)
            local obj_q = sformat("%q", obj_name)
            if not arrs[item_type] then
                arrs[item_type] = true
                assert(obj_names[obj_name] == nil, sformat("obj name duplicate <%s>", obj_name))
                obj_names[obj_name] = true
                tinsert(bodys, interp(tmpl_arr, {
                    obj_name = obj_name,
                    obj_q = obj_q,
                    value_ref = typeref(field.item),
                }))
                tinsert(defines, sformat('_S[%s] = { type = "array" }', obj_q))
                tinsert(returns, sformat("    %s = _S[%s],", format_export_key(obj_name), obj_q))
            end
            field_ref = sformat("_S[%s]", obj_q)
        else
            field_ref = typeref(tp_name)
        end
        tinsert(fields_line, sformat("_S[%s]._fields[%q] = %s", name_q, field_name, field_ref))
        tinsert(fields_list, sformat("%q", field_name))
    end
    local fields_str = tconcat(fields_line, "\n")
    local fields_list_str = tconcat(fields_list, ",")
    tinsert(bodys, interp(tmpl_message, {
        name = name,
        name_q = name_q,
        fields_str = fields_str,
        fields_list_str = fields_list_str,
    }))
end

tinsert(returns, "}")

local ret_content = head
    .. schema_base
    .. tconcat(defines, "\n")
    .. "\n\n"
    .. tconcat(bodys, "\n")
    .. "\n"
    .. tconcat(returns, "\n")
    .. "\n"

write_file(output_filename, ret_content, "w")
print("successfully generated schema to: " .. output_filename)
