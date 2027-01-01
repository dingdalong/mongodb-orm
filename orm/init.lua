local next = next
local select = select
local setmetatable = setmetatable
local getmetatable = getmetatable
local rawget = rawget
local type = type
local tostring = tostring
local table = table
local math_type = math.type
local tointeger = math.tointeger
local mhuge = math.huge
local utf8_len = utf8 and utf8.len or nil

local MAX_BSON_DEPTH = 64

-- 内部元数据使用私有 table 键，彻底与字符串/整数业务键隔离，避免 map["__dirty"] 等写入绕过 __newindex
local K_DIRTY = {}
local K_ALL_DIRTY = {}
local K_PARENT = {}
local K_CHANGED_KEYS = {}
local K_STAGE = {}
local K_SCHEMA = {}

local orm = {}
local _new_doc = nil

local ormdoc_type = setmetatable({}, {
    __tostring = function()
        return "ORM"
    end,
})

local function doc_len(doc)
    return #doc[K_STAGE]
end

local function doc_next(doc, k)
    return next(doc[K_STAGE], k)
end

local function doc_pairs(doc)
    return pairs(doc[K_STAGE])
end

local function doc_ipairs(doc)
    return ipairs(doc[K_STAGE])
end

local function doc_unpack(doc, i, j)
    return table.unpack(doc[K_STAGE], i, j)
end

local function doc_concat(doc, sep, i, j)
    return table.concat(doc[K_STAGE], sep, i, j)
end

local function mark_dirty(doc)
    if not doc[K_DIRTY] then
        doc[K_DIRTY] = true
        local parent = doc[K_PARENT]
        while parent do
            if parent[K_DIRTY] then
                break
            end
            parent[K_DIRTY] = true
            parent = parent[K_PARENT]
        end
    end
end

local function check_bson_key(k, path)
    assert(type(k) == "string" and k ~= "", "invalid bson key at " .. path)
    assert(k:sub(1, 2) ~= "__", "reserved orm key prefix '__' at " .. path)
    assert(k:byte(1) ~= 36, "unsafe bson key starting with '$' at " .. path)
    assert(not k:find(".", 1, true), "unsafe bson key containing '.' at " .. path)
    assert(not k:find("\0", 1, true), "unsafe bson key containing NUL at " .. path)
    assert(not utf8_len or utf8_len(k) ~= nil, "invalid utf8 bson key at " .. path)
end

local function check_bson_scalar(v, path)
    local vt = type(v)
    if vt == "number" then
        assert(v == v and v ~= mhuge and v ~= -mhuge, "non-finite number at " .. path)
    elseif vt == "string" then
        assert(not v:find("\0", 1, true), "unsafe bson string containing NUL at " .. path)
        assert(not utf8_len or utf8_len(v) ~= nil, "invalid utf8 string at " .. path)
    elseif vt ~= "boolean" then
        error("unsupported bson value type " .. vt .. " at " .. path)
    end
end

local function schema_field(schema, k)
    local fields = rawget(schema, "_fields")
    if fields ~= nil then
        return fields[k]
    end
    local val_schema = rawget(schema, "_value_schema")
    if val_schema ~= nil then
        return val_schema
    end
    return schema[k]
end

local function doc_change_value(doc, k, v)
    if getmetatable(v) == ormdoc_type then
        doc[K_SCHEMA]:_check_kv(k, v[K_SCHEMA])
    elseif v ~= nil then
        doc[K_SCHEMA]:_check_kv(k, v)
        check_bson_scalar(v, tostring(k))
        local field_schema = schema_field(doc[K_SCHEMA], k)
        if field_schema and field_schema.type == "integer" then
            v = tointeger(v)
        end
    end
    if v ~= doc[k] then
        doc[K_CHANGED_KEYS][k] = true -- mark changed (even nil)
        local lv = doc[K_STAGE][k]
        if getmetatable(lv) == ormdoc_type then
            lv[K_PARENT] = false -- remove old value's parent
        end
        doc[K_STAGE][k] = v -- current value
        mark_dirty(doc)
    end
end

local function doc_change_recursively(doc, k, v)
    if v == doc[K_STAGE][k] then
        return
    end
    local schema = schema_field(doc[K_SCHEMA], k)
    if not schema or not rawget(schema, "_parse_k") then
        doc[K_SCHEMA]:_check_kv(k, v)
    end
    local lv
    if getmetatable(v) == ormdoc_type then
        assert(not v[K_PARENT], "non-root nodes cannot be assigned to other objects")
        doc[K_SCHEMA]:_check_kv(k, v[K_SCHEMA])
        lv = v
    else
        lv = _new_doc(schema, v)
    end

    lv[K_PARENT] = doc
    doc_change_value(doc, k, lv)
    lv[K_ALL_DIRTY] = true
end

local function doc_change(doc, k, v)
    if type(k) == "string" and k:sub(1, 2) == "__" then
        error("reserved orm key prefix '__' at " .. tostring(doc[K_SCHEMA]))
    end
    -- parse k
    k = doc[K_SCHEMA]:_parse_k(k)
    if doc[K_SCHEMA].type == "map" and type(k) == "string" then
        check_bson_key(k, tostring(doc[K_SCHEMA]))
    end

    if type(v) == "table" then
        doc_change_recursively(doc, k, v)
    elseif doc[k] ~= v then
        doc_change_value(doc, k, v)
    end
end

-- 转为普通表
local function doc_totable(object)
    local lookup_table = {}
    local function _copy(obj)
        if type(obj) ~= "table" then
            return obj
        elseif lookup_table[obj] then
            error("not support circular reference")
        end

        local new_table = {}
        lookup_table[obj] = new_table
        for key, value in pairs(obj) do
            new_table[_copy(key)] = _copy(value)
        end

        return new_table
    end
    return _copy(object)
end

local function _clone_doc(doc)
    assert(getmetatable(doc) == ormdoc_type, "only suppor orm")
    local init = doc_totable(doc)
    return _new_doc(doc[K_SCHEMA], init)
end

local function is_strict_integer(v)
    if type(v) ~= "number" then
        return false
    end
    if math_type then
        return math_type(v) == "integer"
    end
    return tointeger(v) ~= nil and v % 1 == 0
end

-- refer to table.insert()
local function doc_insert(doc, ...)
    assert(getmetatable(doc) == ormdoc_type, "only support orm")
    assert(doc[K_SCHEMA].type == "array", "orm.insert only supports array")
    local argc = select("#", ...)
    assert(argc == 1 or argc == 2, "orm.insert expects (doc, value) or (doc, index, value)")

    local len = doc_len(doc)
    local index, v
    if argc == 1 then
        index = len + 1
        v = select(1, ...)
    else
        index, v = select(1, ...)
        assert(
            is_strict_integer(index) and index >= 1 and index <= len + 1,
            "invalid array insert index: " .. tostring(index)
        )
    end
    assert(v ~= nil, "orm.insert value cannot be nil")

    -- 先完成新值校验与子文档构造，避免校验抛错在移位后留下稀疏空洞
    local prepared
    if type(v) == "table" then
        local elem_schema = schema_field(doc[K_SCHEMA], index)
        if not elem_schema or not rawget(elem_schema, "_parse_k") then
            doc[K_SCHEMA]:_check_kv(index, v)
        end
        if getmetatable(v) == ormdoc_type then
            assert(not v[K_PARENT], "non-root nodes cannot be assigned to other objects")
            doc[K_SCHEMA]:_check_kv(index, v[K_SCHEMA])
            prepared = v
        else
            prepared = _new_doc(elem_schema, v)
        end
    else
        doc[K_SCHEMA]:_check_kv(index, v)
        check_bson_scalar(v, tostring(index))
        local elem_schema = schema_field(doc[K_SCHEMA], index)
        if elem_schema and elem_schema.type == "integer" then
            prepared = tointeger(v)
        else
            prepared = v
        end
    end

    for i = len, index, -1 do
        local elem = doc[K_STAGE][i]
        doc[K_STAGE][i] = nil
        if getmetatable(elem) == ormdoc_type then
            elem[K_PARENT] = false
        end
        doc[i + 1] = elem
    end
    doc[index] = prepared
end

-- refer to table.remove()
local function doc_remove(doc, ...)
    assert(getmetatable(doc) == ormdoc_type, "only support orm")
    assert(doc[K_SCHEMA].type == "array", "orm.remove only supports array")
    local argc = select("#", ...)
    assert(argc <= 1, "orm.remove expects (doc) or (doc, index)")

    local len = doc_len(doc)
    local index
    if argc == 0 or select(1, ...) == nil then
        if len == 0 then
            return nil
        end
        index = len
    else
        index = select(1, ...)
        assert(
            is_strict_integer(index) and index >= 1 and index <= len,
            "invalid array remove index: " .. tostring(index)
        )
    end

    local v = doc[index]
    doc[index] = nil -- trig a clone of doc._lastversion[index] in doc_change()

    for i = index + 1, len do
        local elem = doc[K_STAGE][i]
        doc[K_STAGE][i] = nil
        if getmetatable(elem) == ormdoc_type then
            elem[K_PARENT] = false
        end
        doc[i - 1] = elem
    end
    doc[K_CHANGED_KEYS][len] = true
    mark_dirty(doc)

    return v
end

local function default_pairs(t)
    return doc_pairs(t)
end

local function is_atom_type(v)
    local tp = type(v)
    if tp == "number" or tp == "string" or tp == "boolean" then
        return true
    end
    return false
end

local bson_next
local function is_skip_next(doc, v)
    if is_atom_type(v) or (bson_next(v) ~= nil) then
        return false
    end
    return true
end

local function skip_default_next(doc, k)
    local k1, v1 = next(doc[K_STAGE], k)
    if k1 == nil then
        return k1, v1
    end

    if not is_skip_next(doc, v1) then
        return k1, v1
    end

    return skip_default_next(doc, k1)
end

bson_next = function(doc, k)
    if k ~= nil then
        k = doc[K_SCHEMA]:_parse_k(k)
    end

    local k1, v1 = skip_default_next(doc, k)
    if k1 == nil then
        return k1, v1
    end

    if type(k1) ~= "string" then
        k1 = tostring(k1)
    end
    return k1, v1
end

local function bson_pairs(t)
    return bson_next, t, nil
end

local table_pairs = default_pairs

local function start_serialize()
    assert(table_pairs == default_pairs)
    table_pairs = bson_pairs
end

local function stop_serialize()
    assert(table_pairs == bson_pairs)
    table_pairs = default_pairs
end

-- 处理序列化 map 时把 key 改为 string 类型
function orm.with_bson_encode_context(f, ...)
    start_serialize()
    local ok, ret = pcall(f, ...)
    stop_serialize()
    if not ok then
        error(ret)
    end
    return ret
end

_new_doc = function(schema, init)
    assert(schema, "need schema")
    assert(getmetatable(init) ~= ormdoc_type, "can not orm")

    local init_copy = {}
    for k, v in pairs(init or {}) do
        init_copy[k] = v
        init[k] = nil
    end

    -- use init addr
    local doc = init or {}
    local doc_stage = {}
    setmetatable(doc_stage, {
        __index = function(t, k)
            if k == "__parent" then
                return doc[K_PARENT]
            end
            schema:_check_k(k)
            return rawget(t, k)
        end,
    })

    doc[K_DIRTY] = false
    doc[K_ALL_DIRTY] = false
    doc[K_PARENT] = false
    doc[K_CHANGED_KEYS] = {}
    doc[K_STAGE] = doc_stage
    doc[K_SCHEMA] = schema

    local mt = {
        __index = doc_stage,
        __newindex = doc_change,
        __pairs = function(t)
            -- 正常使用时是 default_pairs , 序列化 bson 时是 bson_pairs
            return table_pairs(t)
        end,
        __ipairs = doc_ipairs,
        __metatable = ormdoc_type, -- avoid copy by ref

        -- 额外接口
        __next = doc_next,
        __unpack = doc_unpack,
        __concat = doc_concat,
        __insert = doc_insert,
        __remove = doc_remove,
    }
    if doc[K_SCHEMA].type == "array" then
        mt.__len = doc_len
    end
    setmetatable(doc, mt)

    for k, v in pairs(init_copy) do
        if type(v) == "table" then
            if getmetatable(v) == ormdoc_type then
                if v[K_PARENT] then
                    v = _clone_doc(v)
                end
            else
                local parsed_k = schema:_parse_k(k)
                local child_schema = schema_field(schema, parsed_k)
                assert(child_schema ~= nil, "not exist key: " .. tostring(k))
                if not rawget(child_schema, "_parse_k") then
                    schema:_check_kv(parsed_k, v)
                end
                v = _new_doc(child_schema, v)
            end
        end
        doc[k] = v
    end
    return doc
end

local function _clear_dirty(doc, watched)
    -- 不可能有环
    watched = watched or {}
    if watched[doc] then
        error("why orm has circular reference")
        return
    end
    watched[doc] = true
    doc[K_DIRTY] = false
    doc[K_ALL_DIRTY] = false
    doc[K_CHANGED_KEYS] = {}
    for _, v in pairs(doc) do
        if getmetatable(v) == ormdoc_type then
            _clear_dirty(v, watched)
        end
    end
end

local function _clear_dirty_marked(doc, watched)
    watched = watched or {}
    if watched[doc] then
        error("why orm has circular reference")
        return
    end
    watched[doc] = true
    doc[K_DIRTY] = false
    doc[K_ALL_DIRTY] = false
    doc[K_CHANGED_KEYS] = {}
    for _, v in pairs(doc[K_STAGE]) do
        if getmetatable(v) == ormdoc_type and (v[K_DIRTY] or v[K_ALL_DIRTY]) then
            _clear_dirty_marked(v, watched)
        end
    end
end

function orm.new(schema, init)
    local doc = _new_doc(schema, init)
    _clear_dirty(doc)
    return doc
end

function orm.clear_dirty(doc)
    assert(getmetatable(doc) == ormdoc_type, "only support orm")
    _clear_dirty_marked(doc)
end

function orm.check_type(doc)
    if type(doc) ~= "table" then
        return false
    end
    local mt = getmetatable(doc)
    return mt == ormdoc_type
end

local function _clear_dirty_zero_copy(doc, visited)
    visited = visited or {}
    if visited[doc] then
        return
    end
    visited[doc] = true

    local changed_keys = doc[K_CHANGED_KEYS]
    local stage = doc[K_STAGE]
    doc[K_DIRTY] = false
    doc[K_CHANGED_KEYS] = {}

    for k, v in pairs(stage) do
        if getmetatable(v) == ormdoc_type then
            if v[K_DIRTY] then
                _clear_dirty_marked(v, visited)
            elseif changed_keys[k] and not is_skip_next(doc, v) then
                _clear_dirty_marked(v, visited)
            end
        end
    end
end

-- 第一阶段只读采集，异常时不破坏任何脏标记，保持原零拷贝引用语义
local function _collect_mongo(doc, set_map, unset_map, path_array, depth)
    local changed_keys = doc[K_CHANGED_KEYS]
    local stage = doc[K_STAGE]
    local is_array = doc[K_SCHEMA].type == "array"

    for k in next, changed_keys do
        path_array[depth] = is_array and (k - 1) or k
        local key = table.concat(path_array, ".", 1, depth)
        path_array[depth] = nil
        local v = stage[k]
        if v == nil then
            unset_map[key] = true
        elseif not is_skip_next(doc, v) then
            set_map[key] = v
        end
    end

    for k, v in pairs(stage) do
        if not changed_keys[k] and getmetatable(v) == ormdoc_type and v[K_DIRTY] then
            path_array[depth] = is_array and (k - 1) or k
            if v[K_ALL_DIRTY] then
                if not is_skip_next(doc, v) then
                    local key = table.concat(path_array, ".", 1, depth)
                    if set_map[key] == nil then
                        set_map[key] = v
                    end
                end
            else
                _collect_mongo(v, set_map, unset_map, path_array, depth + 1)
            end
            path_array[depth] = nil
        end
    end
end

-- 导出独立、无元表、BSON 安全的普通 Lua 数据（整数键 map 转为字符串键，校验数组无空洞与嵌套深度）
local function export_bson(doc, path, depth)
    assert(depth <= MAX_BSON_DEPTH, "BSON nesting depth exceeds maximum limit at " .. path)
    local schema_type = doc[K_SCHEMA].type
    local stage = doc[K_STAGE]

    if schema_type == "array" then
        local count = 0
        local max_idx = 0
        for k in pairs(stage) do
            local iv = type(k) == "number" and tointeger(k) or nil
            assert(iv ~= nil and iv >= 1, "invalid array index at " .. path)
            count = count + 1
            if iv > max_idx then
                max_idx = iv
            end
        end
        assert(
            count == max_idx,
            string.format("sparse array (hole) detected at '%s' (count=%d, max=%d)", path, count, max_idx)
        )
        local out = {}
        for i = 1, count do
            local v = stage[i]
            if getmetatable(v) == ormdoc_type then
                out[i] = export_bson(v, string.format("%s[%d]", path, i), depth + 1)
            else
                out[i] = v
            end
        end
        return out
    end

    local is_map = schema_type == "map"
    local out = {}
    for k, v in pairs(stage) do
        local str_k = is_map and tostring(k) or k
        assert(out[str_k] == nil, "bson key collision: " .. tostring(str_k))
        if getmetatable(v) == ormdoc_type then
            local child_path = path == "" and str_k or (path .. "." .. str_k)
            out[str_k] = export_bson(v, child_path, depth + 1)
        else
            out[str_k] = v
        end
    end
    return out
end

function orm.export(doc)
    assert(getmetatable(doc) == ormdoc_type, "only support orm")
    return export_bson(doc, "", 1)
end

-- plain 模式只读采集：独立普通表快照、整数键 map 转字符串、空容器显式落库、数组整值替换
local function _collect_mongo_plain(doc, set_map, unset_map, path_array, depth)
    assert(depth <= MAX_BSON_DEPTH, "BSON nesting depth exceeds maximum limit")
    local changed_keys = doc[K_CHANGED_KEYS]
    local stage = doc[K_STAGE]
    local is_map = doc[K_SCHEMA].type == "map"

    for k in next, changed_keys do
        path_array[depth] = is_map and tostring(k) or k
        local key = table.concat(path_array, ".", 1, depth)
        local v = stage[k]
        if v == nil then
            unset_map[key] = true
        elseif getmetatable(v) == ormdoc_type then
            set_map[key] = export_bson(v, key, depth + 1)
        else
            set_map[key] = v
        end
        path_array[depth] = nil
    end

    for k, v in pairs(stage) do
        if not changed_keys[k] and getmetatable(v) == ormdoc_type and v[K_DIRTY] then
            path_array[depth] = is_map and tostring(k) or k
            if v[K_SCHEMA].type == "array" or v[K_ALL_DIRTY] then
                local key = table.concat(path_array, ".", 1, depth)
                set_map[key] = export_bson(v, key, depth + 1)
            else
                _collect_mongo_plain(v, set_map, unset_map, path_array, depth + 1)
            end
            path_array[depth] = nil
        end
    end
end

function orm.commit_mongo(doc, opts)
    assert(getmetatable(doc) == ormdoc_type, "only support orm")
    local plain = type(opts) == "table" and opts.plain == true
    if plain then
        assert(doc[K_SCHEMA].type ~= "array", "commit_mongo root cannot be an array")
    end
    if not doc[K_DIRTY] then
        return false, {}
    end

    local set_map = {}
    local unset_map = {}
    if plain then
        _collect_mongo_plain(doc, set_map, unset_map, {}, 1)
    else
        _collect_mongo(doc, set_map, unset_map, {}, 1)
    end

    local result = {}
    if next(set_map) ~= nil then
        result["$set"] = set_map
    end
    if next(unset_map) ~= nil then
        result["$unset"] = unset_map
    end

    -- 第二阶段：采集无误后再统一清脏
    if plain then
        _clear_dirty_marked(doc)
    else
        _clear_dirty_zero_copy(doc)
    end

    if next(result) == nil then
        return false, {}
    end
    return true, result
end

function orm.is_dirty(doc)
    return doc[K_DIRTY]
end

function orm.clone(doc)
    return _clone_doc(doc)
end

function orm.is_orm(doc)
    return getmetatable(doc) == ormdoc_type
end

function orm.reload_schema(old_schema, new_schema)
    assert(old_schema, "need old_schema")
    assert(new_schema, "need new_schema")
    for schema_name, schema_obj in pairs(old_schema) do
        local new_schema_obj = new_schema[schema_name]
        if new_schema_obj then
            -- 去掉 schema 的元表
            setmetatable(schema_obj, nil)
            for k, v in pairs(schema_obj) do
                schema_obj[k] = nil
            end
            -- 重新赋值
            for k, v in pairs(new_schema_obj) do
                schema_obj[k] = v
            end
            setmetatable(schema_obj, getmetatable(new_schema_obj))
        else
            old_schema[schema_name] = nil
        end
    end
    for schema_name, new_schema_obj in pairs(new_schema) do
        if old_schema[schema_name] == nil then
            old_schema[schema_name] = new_schema_obj
        end
    end
end

orm.field_schema = schema_field
orm.next = doc_next
orm.unpack = doc_unpack
orm.concat = doc_concat
orm.insert = doc_insert
orm.remove = doc_remove
orm.totable = doc_totable

return orm
