local orm = require "orm"
local schema = require "spec.schema"

--------------------------------------------------------------------------------
-- Helpers: BSON 安全校验器 + MongoDB $set/$unset 模拟执行器（含路径冲突检测）
--------------------------------------------------------------------------------

local function deep_copy(v)
    if type(v) ~= "table" then
        return v
    end
    local out = {}
    for k, val in pairs(v) do
        out[deep_copy(k)] = deep_copy(val)
    end
    return out
end

local function assert_plain_bson_safe(tbl, path, is_root, depth)
    path = path or "$"
    depth = depth or 1
    assert(type(tbl) == "table", "expected table at " .. path)
    assert(getmetatable(tbl) == nil, "must not carry metatable at " .. path)
    assert(depth <= 64, "BSON depth exceeded at " .. path)

    local has_str = false
    local int_count = 0
    local max_int = 0

    for k, v in pairs(tbl) do
        local kt = type(k)
        local child_path
        if kt == "string" then
            assert(k ~= "", "empty string key at " .. path)
            assert(k:byte(1) ~= 36, "key starts with '$' at " .. path)
            assert(not k:find(".", 1, true), "key contains '.' at " .. path)
            assert(not k:find("\0", 1, true), "key contains NUL at " .. path)
            assert(utf8.len(k) ~= nil, "invalid UTF-8 key at " .. path)
            has_str = true
            child_path = path .. "." .. k
        elseif kt == "number" then
            assert(math.type(k) == "integer" and k >= 1, "invalid integer key at " .. path)
            int_count = int_count + 1
            if k > max_int then
                max_int = k
            end
            child_path = path .. "[" .. k .. "]"
        else
            error("invalid key type " .. kt .. " at " .. path)
        end

        local vt = type(v)
        if vt == "table" then
            assert_plain_bson_safe(v, child_path, false, depth + 1)
        elseif vt == "string" then
            assert(not (#v > 1 and v:byte(1) == 0), "NUL-prefixed string at " .. child_path)
            assert(utf8.len(v) ~= nil, "invalid UTF-8 string at " .. child_path)
        elseif vt == "number" then
            assert(v == v and v ~= math.huge and v ~= -math.huge, "non-finite number at " .. child_path)
        elseif vt ~= "boolean" then
            error("invalid value type " .. vt .. " at " .. child_path)
        end
    end

    assert(not (has_str and int_count > 0), "mixed string and integer keys at " .. path)
    if is_root then
        assert(int_count == 0, "BSON root document cannot have integer keys")
    end
    if int_count > 0 then
        assert(int_count == max_int, "sparse array at " .. path)
    end
end

local function split_path(path)
    local parts = {}
    local pos = 1
    while true do
        local dot = path:find(".", pos, true)
        local seg = dot and path:sub(pos, dot - 1) or path:sub(pos)
        assert(seg ~= "", "empty path segment in: " .. path)
        parts[#parts + 1] = seg
        if not dot then
            break
        end
        pos = dot + 1
    end
    return parts
end

local function assert_valid_mongo_update(update)
    assert(type(update) == "table" and getmetatable(update) == nil, "update must be plain table")
    for op in pairs(update) do
        assert(op == "$set" or op == "$unset", "unexpected mongo operator: " .. tostring(op))
    end

    local all_paths = {}
    if update["$set"] ~= nil then
        assert(getmetatable(update["$set"]) == nil, "$set must be plain table")
        for path, val in pairs(update["$set"]) do
            assert(type(path) == "string" and path ~= "", "invalid $set path")
            assert(all_paths[path] == nil, "duplicate path: " .. path)
            all_paths[path] = true
            local segs = split_path(path)
            if type(val) == "table" then
                assert_plain_bson_safe(val, path, false, #segs + 1)
            elseif type(val) == "string" then
                assert(not (#val > 1 and val:byte(1) == 0), "NUL-prefixed string at " .. path)
                assert(utf8.len(val) ~= nil, "invalid UTF-8 at " .. path)
            elseif type(val) == "number" then
                assert(val == val and val ~= math.huge and val ~= -math.huge, "non-finite number at " .. path)
            else
                assert(type(val) == "boolean", "invalid $set value type: " .. type(val))
            end
        end
    end

    if update["$unset"] ~= nil then
        assert(getmetatable(update["$unset"]) == nil, "$unset must be plain table")
        for path, val in pairs(update["$unset"]) do
            assert(type(path) == "string" and path ~= "", "invalid $unset path")
            assert(all_paths[path] == nil, "path conflict between $set and $unset: " .. path)
            all_paths[path] = true
            assert(val == true or val == "" or val == 1, "invalid $unset marker")
            split_path(path)
        end
    end

    local path_list = {}
    for p in pairs(all_paths) do
        path_list[#path_list + 1] = p
    end
    table.sort(path_list)
    for i = 1, #path_list - 1 do
        local a = path_list[i]
        local b = path_list[i + 1]
        if b:sub(1, #a + 1) == a .. "." then
            error(string.format("MongoDB parent-child path conflict: '%s' vs '%s'", a, b))
        end
    end
end

local function apply_mongo_update(doc, update)
    assert_valid_mongo_update(update)
    local out = deep_copy(doc)

    if update["$set"] then
        for path, val in pairs(update["$set"]) do
            local segs = split_path(path)
            local cur = out
            for i = 1, #segs - 1 do
                local seg = segs[i]
                if cur[seg] == nil then
                    cur[seg] = {}
                end
                assert(type(cur[seg]) == "table", "cannot traverse scalar at " .. path)
                cur = cur[seg]
            end
            cur[segs[#segs]] = deep_copy(val)
        end
    end

    if update["$unset"] then
        for path in pairs(update["$unset"]) do
            local segs = split_path(path)
            local cur = out
            local ok = true
            for i = 1, #segs - 1 do
                local seg = segs[i]
                if type(cur[seg]) ~= "table" then
                    ok = false
                    break
                end
                cur = cur[seg]
            end
            if ok then
                cur[segs[#segs]] = nil
            end
        end
    end

    return out
end

describe("ORM 增量等价性与边界验证", function()
    it("写入期拦截非法 BSON 键与值，避免污染脏状态", function()
        local person = schema.Person.new({
            id = 1,
            name = "ok",
            phonemap = {},
        })

        assert.has_error(function()
            person.phonemap["a.b"] = 1
        end)
        assert.has_error(function()
            person.phonemap["$set"] = 1
        end)
        assert.has_error(function()
            person.phonemap[""] = 1
        end)
        assert.has_error(function()
            person.name = "\0\10"
        end)
        assert.has_error(function()
            person.name = "\255\254"
        end)
        assert.is_false(orm.is_dirty(person))

        person.phonemap["home"] = 2
        person.name = "fixed"
        local dirty, patch = orm.commit_mongo(person, { plain = true })
        assert.is_true(dirty)
        assert.are.same({ ["$set"] = { ["phonemap.home"] = 2, name = "fixed" } }, patch)
        assert.is_false(orm.is_dirty(person))
    end)

    it("验证常用 Lua 表操作与 clear_dirty", function()
        local person = schema.Person.new({
            id = 1,
            phone = {
                { number = "111", type = 1 },
                { number = "222", type = 2 },
            },
            i2s = { [10] = "a", [20] = "b" },
        })
        assert.equals(2, #person.phone)
        local nums = {}
        for i, p in ipairs(person.phone) do
            nums[i] = p.number
        end
        assert.are.same({ "111", "222" }, nums)

        local keys = {}
        for k in pairs(person.i2s) do
            keys[#keys + 1] = k
        end
        table.sort(keys)
        assert.are.same({ 10, 20 }, keys)

        person.id = 2
        assert.is_true(orm.is_dirty(person))
        orm.clear_dirty(person)
        assert.is_false(orm.is_dirty(person))
        local dirty, patch = orm.commit_mongo(person, { plain = true })
        assert.is_false(dirty)
        assert.are.same({}, patch)
    end)

    it("同批混合子字段修改、整体替换与删除不产生父子路径冲突", function()
        local doc = {
            person = {
                ["1"] = {
                    id = 1,
                    name = "old",
                    i2s = { ["1"] = "a", ["2"] = "b" },
                    onephone = { number = "100", type = 1 },
                },
            },
        }
        local book = schema.AddressBook.new(deep_copy(doc))
        book.person[1].i2s[1] = "a2"
        book.person[1] = { id = 1, name = "new", i2s = { ["3"] = "c" } }
        book.person[1].name = "newer"

        local expected = orm.export(book)
        local dirty, patch = orm.commit_mongo(book, { plain = true })
        assert.is_true(dirty)
        assert_valid_mongo_update(patch)
        local after = apply_mongo_update(doc, patch)
        assert.are.same(expected, orm.export(schema.AddressBook.new(deep_copy(after))))
    end)

    it("AddressBook 300 轮随机多步修改满足 B == C", function()
        local seed = 20261215
        local function rand_int(lo, hi)
            seed = (seed * 1103515245 + 12345) % 0x80000000
            return lo + (seed % (hi - lo + 1))
        end

        local int_keys = { 1, 2, 3, 1001 }
        local str_keys = { "home", "work", "mobile" }

        local function mutate(book)
            local op = rand_int(1, 16)
            if op == 1 then
                book.person = {}
            elseif op == 2 then
                book.person = nil
            elseif op == 3 then
                if not book.person then book.person = {} end
                local k = int_keys[rand_int(1, #int_keys)]
                book.person[k] = {
                    id = k,
                    name = "p_" .. rand_int(1, 50),
                    i2s = { [rand_int(1, 3)] = "s_" .. rand_int(1, 20) },
                    phonemap = { [str_keys[rand_int(1, #str_keys)]] = rand_int(1, 9) },
                    phone = { { number = "n_" .. rand_int(1, 99), type = rand_int(1, 3) } },
                }
            elseif op == 4 then
                if book.person then
                    book.person[int_keys[rand_int(1, #int_keys)]] = nil
                end
            elseif op <= 16 then
                if not book.person then return end
                local p = book.person[int_keys[rand_int(1, #int_keys)]]
                if not p then return end
                if op == 5 then
                    p.name = "n_" .. rand_int(1, 100)
                elseif op == 6 then
                    p.name = nil
                elseif op == 7 then
                    p.onephone = { number = "op_" .. rand_int(1, 50), type = rand_int(1, 5) }
                elseif op == 8 then
                    if p.onephone then
                        p.onephone.number = "op2_" .. rand_int(1, 50)
                    else
                        p.onephone = {}
                    end
                elseif op == 9 then
                    p.onephone = nil
                elseif op == 10 then
                    if not p.i2s then p.i2s = {} end
                    local ik = rand_int(1, 4)
                    p.i2s[ik] = (rand_int(0, 1) == 0) and ("v_" .. rand_int(1, 30)) or nil
                elseif op == 11 then
                    p.i2s = {}
                elseif op == 12 then
                    if not p.phonemap then p.phonemap = {} end
                    local sk = str_keys[rand_int(1, #str_keys)]
                    p.phonemap[sk] = (rand_int(0, 1) == 0) and rand_int(1, 99) or nil
                elseif op == 13 then
                    if not p.phonemapkv then p.phonemapkv = {} end
                    local sk = str_keys[rand_int(1, #str_keys)]
                    if rand_int(0, 2) == 0 then
                        p.phonemapkv[sk] = nil
                    elseif p.phonemapkv[sk] and rand_int(0, 1) == 0 then
                        p.phonemapkv[sk].type = rand_int(1, 9)
                    else
                        p.phonemapkv[sk] = { number = "kv_" .. rand_int(1, 50), type = rand_int(1, 5) }
                    end
                elseif op == 14 then
                    if not p.phone then p.phone = {} end
                    if #p.phone < 4 then
                        orm.insert(p.phone, rand_int(1, #p.phone + 1), {
                            number = "arr_" .. rand_int(1, 99),
                            type = rand_int(1, 5),
                        })
                    else
                        orm.remove(p.phone, rand_int(1, #p.phone))
                    end
                elseif op == 15 then
                    if p.phone and #p.phone > 0 then
                        p.phone[rand_int(1, #p.phone)].number = "edit_" .. rand_int(1, 99)
                    end
                elseif op == 16 then
                    if p.phone and #p.phone > 0 then
                        orm.remove(p.phone, rand_int(1, #p.phone))
                    end
                end
            end
        end

        local db_doc = {}
        local book = schema.AddressBook.new(deep_copy(db_doc))

        for round = 1, 300 do
            local steps = rand_int(1, 8)
            for _ = 1, steps do
                mutate(book)
            end

            local expected_b = orm.export(book)
            assert_plain_bson_safe(expected_b, "$", true)
            local expected_lua = orm.totable(book)

            local dirty, patch = orm.commit_mongo(book, { plain = true })
            assert.is_false(orm.is_dirty(book))
            if dirty then
                db_doc = apply_mongo_update(db_doc, patch)
            end

            local reloaded_c = schema.AddressBook.new(deep_copy(db_doc))
            assert.are.same(expected_b, orm.export(reloaded_c), "B != C at round " .. round)
            assert.are.same(expected_lua, orm.totable(reloaded_c), "totable mismatch at round " .. round)
        end
    end)

    it("单根多模块树 role.modules 增量更新合并且满足 B == C", function()
        local db_doc = {
            _version = 1,
            rid = 100001,
            account = "u1",
            modules = {
                bag = {
                    bags = {
                        ["101"] = {
                            res_type = 101,
                            res = {
                                ["1001"] = { res_id = 1001, res_size = 5 },
                            },
                        },
                    },
                },
                mail = {
                    _version = 1,
                    mails = {},
                },
            },
        }
        local role = schema.role.new(deep_copy(db_doc))
        -- 模拟各业务模块各自持有子树引用
        local bag_data = role.modules.bag
        local mail_data = role.modules.mail

        role.last_login_time = 1780000000
        bag_data.bags[101].res[1001].res_size = 20
        bag_data.bags[101].res[1002] = { res_id = 1002, res_size = 1 }
        mail_data.mails[5001] = {
            mail_id = 5001,
            cfg_id = 10,
            send_time = 1780000000,
            title = { zh = "欢迎" },
        }

        local expected_b = orm.export(role)
        local dirty, patch = orm.commit_mongo(role, { plain = true })
        assert.is_true(dirty)
        assert.are.same({
            ["$set"] = {
                ["last_login_time"] = 1780000000,
                ["modules.bag.bags.101.res.1001.res_size"] = 20,
                ["modules.bag.bags.101.res.1002"] = { res_id = 1002, res_size = 1 },
                ["modules.mail.mails.5001"] = {
                    mail_id = 5001,
                    cfg_id = 10,
                    send_time = 1780000000,
                    title = { zh = "欢迎" },
                },
            },
        }, patch)

        db_doc = apply_mongo_update(db_doc, patch)
        assert.are.same(expected_b, orm.export(schema.role.new(deep_copy(db_doc))))
    end)
end)
