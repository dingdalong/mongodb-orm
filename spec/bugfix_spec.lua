local orm = require "orm"
local schema = require "spec.schema"

describe("ORM bugfixes", function()
    it("替换已有子对象时清理旧对象的 __parent", function()
        local book = schema.AddressBook.new({
            person = {
                [1] = { id = 1, name = "a" },
            },
        })
        local old_person = book.person[1]
        book.person[1] = { id = 1, name = "b" }
        assert.is_false(old_person.__parent)

        local is_dirty = orm.commit_mongo(book)
        assert.is_true(is_dirty)
        assert.is_false(orm.is_dirty(book))

        old_person.name = "mutated_old"
        assert.is_false(orm.is_dirty(book))
    end)

    it("同对象自赋值不报错，类型不匹配赋值不污染 __parent，基础字段赋 table 报类型错", function()
        local person = schema.Person.new({
            id = 1,
            name = "a",
            onephone = { number = "111", type = 1 },
        })
        person.onephone = person.onephone
        assert.is_false(orm.is_dirty(person))

        local other = schema.bag.new({ res_type = 1 })
        assert.has_error(function()
            person.onephone = other
        end)
        assert.is_false(other.__parent)

        assert.error_matches(function()
            person.id = { a = 1 }
        end, "not equal v type%. need integer")
    end)

    it("orm.insert 与 orm.remove 移位后保留元素 __parent，且空数组 remove 返回 nil", function()
        local person = schema.Person.new({
            id = 1,
            name = "a",
            phone = {
                { number = "1", type = 1 },
                { number = "2", type = 2 },
            },
        })
        local p1 = person.phone[1]
        local p2 = person.phone[2]

        orm.insert(person.phone, 1, { number = "0", type = 0 })
        assert.equals(person.phone, p1.__parent)
        assert.equals(person.phone, p2.__parent)
        orm.commit_mongo(person)

        p2.number = "22"
        assert.is_true(orm.is_dirty(person))
        orm.commit_mongo(person)

        local removed = orm.remove(person.phone, 1)
        assert.is_false(removed.__parent)
        assert.equals(person.phone, p1.__parent)
        assert.equals(person.phone, p2.__parent)
        orm.commit_mongo(person)

        p2.number = "222"
        assert.is_true(orm.is_dirty(person))

        -- 空数组 remove 不崩溃
        local empty_person = schema.Person.new({ id = 2, phone = {} })
        assert.is_nil(orm.remove(empty_person.phone))
    end)

    it("reload_schema 同步新增的 schema 且 integer 字段自动规整为整型", function()
        local old_s = { a = { x = 1 } }
        local new_s = { a = { x = 2 }, b = { y = 3 } }
        orm.reload_schema(old_s, new_s)
        assert.equals(2, old_s.a.x)
        assert.are.same({ y = 3 }, old_s.b)

        local person = schema.Person.new({ id = 1, name = "a" })
        person.id = 42.0
        assert.equals("integer", math.type(person.id))
        assert.equals(42, person.id)
    end)

    it("默认 commit_mongo 保持零拷贝引用语义且支持 orm.clear_dirty", function()
        local book = schema.AddressBook.new({
            person = {
                [1] = { id = 1, name = "a" },
            },
        })
        book.person[2] = { id = 2, name = "b" }
        local is_dirty, ret = orm.commit_mongo(book)
        assert.is_true(is_dirty)
        assert.equals(book.person[2], ret["$set"]["person.2"])
        assert.is_false(orm.is_dirty(book))

        book.person[1].name = "c"
        assert.is_true(orm.is_dirty(book))
        orm.clear_dirty(book)
        assert.is_false(orm.is_dirty(book))
    end)

    it("plain 模式支持独立 BSON 快照、清空容器、数组整值更新与异常保留脏状态", function()
        local book = schema.AddressBook.new({
            person = {
                [1] = {
                    id = 1,
                    name = "a",
                    phone = {
                        { number = "1", type = 1 },
                        { number = "2", type = 2 },
                    },
                    i2s = { [10] = "ten" },
                },
            },
        })

        -- 导出完整 BSON 安全表（整数键转为字符串键，无元表）
        local exported = orm.export(book)
        assert.is_nil(getmetatable(exported))
        assert.equals("ten", exported.person["1"].i2s["10"])

        -- plain 模式增量独立于后续修改
        book.person[1].i2s[20] = "twenty"
        local is_dirty, patch = orm.commit_mongo(book, { plain = true })
        assert.is_true(is_dirty)
        assert.are.same({ ["$set"] = { ["person.1.i2s.20"] = "twenty" } }, patch)
        assert.is_nil(getmetatable(patch))

        book.person[1].i2s[10] = "changed"
        assert.equals("ten", exported.person["1"].i2s["10"])

        -- 制造稀疏数组空洞，验证 plain 模式提取异常保留脏状态，修复后完整提交
        book.person[1].name = "b"
        book.person[1].phone[1] = nil
        local ok = pcall(orm.commit_mongo, book, { plain = true })
        assert.is_false(ok)
        assert.is_true(orm.is_dirty(book))
        assert.is_true(orm.is_dirty(book.person[1]))

        book.person[1].phone[1] = { number = "1new", type = 1 }
        local ok_dirty, ok_patch = orm.commit_mongo(book, { plain = true })
        assert.is_true(ok_dirty)
        assert.equals("b", ok_patch["$set"]["person.1.name"])
        assert.equals("changed", ok_patch["$set"]["person.1.i2s.10"])
        assert.equals("1new", ok_patch["$set"]["person.1.phone"][1].number)
        assert.is_nil(getmetatable(ok_patch["$set"]["person.1.phone"]))
        assert.is_false(orm.is_dirty(book))

        -- 删除最后一个数组元素与清空整个 Map 均明确持久化空容器
        orm.remove(book.person[1].phone, 2)
        orm.remove(book.person[1].phone, 1)
        local arr_dirty, arr_patch = orm.commit_mongo(book, { plain = true })
        assert.is_true(arr_dirty)
        assert.is_nil(arr_patch["$unset"])
        assert.are.same({}, arr_patch["$set"]["person.1.phone"])

        book.person = {}
        local empty_dirty, empty_patch = orm.commit_mongo(book, { plain = true })
        assert.is_true(empty_dirty)
        assert.are.same({ ["$set"] = { person = {} } }, empty_patch)
        assert.is_nil(getmetatable(empty_patch["$set"].person))
    end)

    it("写入期拦截非法 BSON 键、__ 保留前缀与非法标量值且不污染脏状态或 __parent", function()
        local person = schema.Person.new({
            id = 1,
            name = "hero",
            phonemap = {},
            phonemapkv = {},
        })
        local phone_node = schema.PhoneNumber.new({ number = "123", type = 1 })

        -- 非法字符串键（空串/内部元数据同名键/__保留前缀/$/./NUL/非法 UTF-8）在写入期即拒绝，且不污染子节点 __parent 与脏传播
        for _, bad_key in ipairs({
            "",
            "__dirty",
            "__all_dirty",
            "__parent",
            "__changed_keys",
            "__stage",
            "__schema",
            "__reserved",
            "$op",
            "a.b",
            "a\0b",
            "\255",
        }) do
            assert.has_error(function()
                person.phonemap[bad_key] = 1
            end)
            assert.has_error(function()
                person.phonemapkv[bad_key] = phone_node
            end)
            assert.is_false(phone_node.__parent)
        end
        assert.has_error(function()
            person["__parent"] = nil
        end)
        assert.has_error(function()
            person["__dirty"] = true
        end)
        assert.is_false(orm.is_dirty(person))

        -- 拦截内部保留键后，后续正常写入依然准确向根对象传播脏状态
        person.phonemap.valid_key = 7
        assert.is_true(orm.is_dirty(person))
        orm.clear_dirty(person)
        assert.is_false(orm.is_dirty(person))

        -- 非法标量（含 NUL 字符串、非法 UTF-8、NaN/Inf）在写入期即拒绝
        assert.has_error(function()
            person.name = "\0\10"
        end)
        assert.has_error(function()
            person.name = "mid\0nul"
        end)
        assert.has_error(function()
            person.name = "\255"
        end)
        assert.has_error(function()
            person.id = 0 / 0
        end)
        assert.has_error(function()
            person.id = math.huge
        end)
        assert.has_error(function()
            person.id = -math.huge
        end)

        assert.is_false(orm.is_dirty(person))
    end)

    it("proto2lua 正确解析同行多字段、optional 与 import public，且拒绝未支持语法和 __ 保留前缀", function()
        local tmp_dir = os.tmpname()
        os.remove(tmp_dir)
        assert(os.execute(string.format('mkdir -p "%s"', tmp_dir)))
        finally(function()
            os.execute(string.format('rm -rf "%s"', tmp_dir))
        end)

        -- 1. 合法 proto：同行多字段 + optional + import public + 嵌套 message
        local f_sub = assert(io.open(tmp_dir .. "/sub.proto", "w"))
        f_sub:write([[
syntax = "proto3";
message Sub {
    int32 id = 1; int32 count = 2;
    optional string text = 3;
}
]])
        f_sub:close()

        local f_main = assert(io.open(tmp_dir .. "/main.proto", "w"))
        f_main:write([[
syntax = "proto3";
import public "sub.proto";
message Root {
    Sub sub = 1;
    map<int64, Sub> items = 2;
    repeated int32 slots = 3;
}
]])
        f_main:close()

        local out_ok = tmp_dir .. "/ok_define.lua"
        assert(os.execute(string.format('lua tools/proto2lua.lua "%s" "%s" >/dev/null 2>&1', out_ok, tmp_dir)))
        local def = assert(loadfile(out_ok, "t"))()
        assert.equals("integer", def.Sub.id.type)
        assert.equals("integer", def.Sub.count.type)
        assert.equals("string", def.Sub.text.type)
        assert.equals("map", def.Root.items.type)
        assert.equals("array", def.Root.slots.type)

        -- 2. 未支持 oneof / 未知语法 / __ 保留前缀字段必须显式报错，绝不静默忽略
        local bad_cases = {
            [[
syntax = "proto3";
message BadOneof {
    oneof choice { int32 a = 1; string b = 2; }
}
]],
            [[
syntax = "proto3";
message BadReservedPrefix {
    int32 __dirty = 1;
}
]],
            [[
syntax = "proto3";
message BadField {
    reserved 1, 2;
}
]],
        }
        for idx, proto_src in ipairs(bad_cases) do
            local bad_dir = tmp_dir .. "/bad_" .. idx
            assert(os.execute(string.format('mkdir -p "%s"', bad_dir)))
            local fb = assert(io.open(bad_dir .. "/bad.proto", "w"))
            fb:write(proto_src)
            fb:close()
            local ok_run = os.execute(string.format(
                'lua tools/proto2lua.lua "%s/out.lua" "%s" >/dev/null 2>&1',
                bad_dir,
                bad_dir
            ))
            assert.is_falsy(ok_run, "应拒绝非法 proto case #" .. idx)
        end
    end)

    it("orm.insert 与 orm.remove 校验目标类型、非法下标（含 false）并在校验失败时保持原数组完整无空洞", function()
        local person = schema.Person.new({
            id = 1,
            name = "hero",
            phone = {
                { number = "1", type = 1 },
                { number = "2", type = 2 },
            },
            phonemap = { home = 1 },
        })
        local p1 = person.phone[1]
        local p2 = person.phone[2]

        -- 非数组目标必须拒绝
        assert.has_error(function()
            orm.insert(person, 1, "x")
        end)
        assert.has_error(function()
            orm.remove(person, 1)
        end)
        assert.has_error(function()
            orm.insert(person.phonemap, 1, 1)
        end)
        assert.has_error(function()
            orm.remove(person.phonemap, 1)
        end)

        -- 非法下标（0、负数、越界、浮点、字符串、false、nil 值）必须拒绝且不污染原数组与脏状态
        for _, bad_idx in ipairs({ 0, -1, 3, 1.5, "1", false }) do
            assert.error_matches(function()
                orm.remove(person.phone, bad_idx)
            end, "invalid array remove index")
        end
        for _, bad_idx in ipairs({ 0, -1, 4, 1.5, "1", false }) do
            assert.error_matches(function()
                orm.insert(person.phone, bad_idx, { number = "x", type = 9 })
            end, "invalid array insert index")
        end
        assert.has_error(function()
            orm.insert(person.phone)
        end)
        assert.has_error(function()
            orm.insert(person.phone, nil)
        end)
        assert.has_error(function()
            orm.insert(person.phone, 1, nil)
        end)

        -- 空数组显式传非法下标（含 false 与 0）也必须拒绝，仅省略/nil 时返回 nil
        local empty_person = schema.Person.new({ id = 2, phone = {} })
        assert.is_nil(orm.remove(empty_person.phone))
        assert.is_nil(orm.remove(empty_person.phone, nil))
        assert.has_error(function()
            orm.remove(empty_person.phone, false)
        end)
        assert.has_error(function()
            orm.remove(empty_person.phone, 0)
        end)
        assert.has_error(function()
            orm.remove(empty_person.phone, 1)
        end)

        -- insert 新值校验失败时不得移位或留下空洞，原数组 __parent 与脏状态保持干净
        local wrong_schema = schema.bag.new({ res_type = 1 })
        assert.has_error(function()
            orm.insert(person.phone, 1, wrong_schema)
        end)
        assert.is_false(wrong_schema.__parent)
        assert.has_error(function()
            orm.insert(person.phone, 1, p1)
        end)
        assert.has_error(function()
            orm.insert(person.phone, 1, { number = 123, type = 1 })
        end)
        assert.has_error(function()
            orm.insert(person.phone, 1, { unknown_field = 1 })
        end)

        assert.equals(2, #person.phone)
        assert.equals(p1, person.phone[1])
        assert.equals(p2, person.phone[2])
        assert.equals(person.phone, p1.__parent)
        assert.equals(person.phone, p2.__parent)
        assert.is_false(orm.is_dirty(person))

        -- 仍可正常 plain 提交
        person.phone[1].number = "1_ok"
        local dirty, patch = orm.commit_mongo(person, { plain = true })
        assert.is_true(dirty)
        assert.equals("1_ok", patch["$set"]["phone"][1].number)
    end)

    it("Schema 元数据与业务字段彻底隔离，且 map/array 元表不干扰 field_schema 查询", function()
        -- 1. 未声明 type/new/fields/_parse_k/_fields 的结构禁止读写这些元字段
        local person = schema.Person.new({ id = 1, name = "a" })
        for _, meta_key in ipairs({ "type", "new", "fields", "_fields", "_parse_k", "_check_k", "_check_kv" }) do
            assert.has_error(function()
                local _ = person[meta_key]
            end)
            assert.has_error(function()
                person[meta_key] = "struct"
            end)
        end
        assert.is_false(orm.is_dirty(person))

        -- 2. PhoneNumber 含名为 type 的业务字段，其 schema.type 仍为 "struct" 且业务字段正常读写
        assert.equals("struct", schema.PhoneNumber.type)
        assert.equals("integer", orm.field_schema(schema.PhoneNumber, "type").type)
        local phone = schema.PhoneNumber.new({ number = "110", type = 3 })
        assert.equals(3, phone.type)
        phone.type = 4
        local dirty, patch = orm.commit_mongo(phone, { plain = true })
        assert.is_true(dirty)
        assert.are.same({ ["$set"] = { type = 4 } }, patch)

        -- 3. map / array 独立通过 _value_schema 获取元素定义，彻底隔绝 type/new/_parse_k/_check_k/_check_kv/_value_schema/_fields 键冲突
        assert.equals("map", schema.map_string_PhoneNumber.type)
        for _, map_meta_key in ipairs({ "home", "type", "new", "fields", "_fields", "_value_schema", "_parse_k", "_check_k", "_check_kv" }) do
            assert.equals(schema.PhoneNumber, orm.field_schema(schema.map_string_PhoneNumber, map_meta_key))
        end
        assert.equals("array", schema.arr_PhoneNumber.type)
        assert.equals(schema.PhoneNumber, orm.field_schema(schema.arr_PhoneNumber, 1))

        -- 实操写入与导出 map["type"] / map["new"] / map["_check_k"] / map["_value_schema"]（含初始化与后续赋值）
        local p_map = schema.Person.new({
            id = 2,
            name = "map_meta_owner",
            phonemapkv = {
                type = { number = "100", type = 1 },
                new = { number = "200", type = 2 },
            },
            phonemap = {
                type = 10,
                new = 20,
            },
        })
        p_map.phonemapkv["_parse_k"] = { number = "300", type = 3 }
        p_map.phonemapkv["_value_schema"] = { number = "400", type = 4 }
        p_map.phonemap["_check_k"] = 30
        p_map.phonemap["_check_kv"] = 40
        local exported_map = orm.export(p_map)
        assert.equals("100", exported_map.phonemapkv.type.number)
        assert.equals("200", exported_map.phonemapkv.new.number)
        assert.equals("300", exported_map.phonemapkv._parse_k.number)
        assert.equals("400", exported_map.phonemapkv._value_schema.number)
        assert.equals(10, exported_map.phonemap.type)
        assert.equals(20, exported_map.phonemap.new)
        assert.equals(30, exported_map.phonemap._check_k)
        assert.equals(40, exported_map.phonemap._check_kv)
        local d_map, patch_map = orm.commit_mongo(p_map, { plain = true })
        assert.is_true(d_map)
        assert.equals("300", patch_map["$set"]["phonemapkv._parse_k"].number)
        assert.equals(40, patch_map["$set"]["phonemap._check_kv"])

        -- 4. 端到端生成含 type / new / fields / _parse_k / repeated bool 的 proto schema 并正常操作
        local tmp_dir = os.tmpname()
        os.remove(tmp_dir)
        assert(os.execute(string.format('mkdir -p "%s"', tmp_dir)))
        finally(function()
            os.execute(string.format('rm -rf "%s"', tmp_dir))
        end)

        local f = assert(io.open(tmp_dir .. "/meta_fields.proto", "w"))
        f:write([[
syntax = "proto3";
message MetaItem {
    int32 type = 1;
    string new = 2;
    int32 fields = 3;
    string _parse_k = 4;
    repeated bool flags = 5;
    map<string, int32> attrs = 6;
    map<string, bool> bool_flags = 7;
}
]])
        f:close()
        assert(os.execute(string.format('lua tools/proto2lua.lua "%s/def.lua" "%s" >/dev/null 2>&1', tmp_dir, tmp_dir)))
        assert(os.execute(string.format('lua tools/gen_schema.lua "%s/schema.lua" "%s/def.lua" >/dev/null 2>&1', tmp_dir, tmp_dir)))
        local gen = assert(loadfile(tmp_dir .. "/schema.lua", "t"))()
        assert.equals("struct", gen.MetaItem.type)
        local item = gen.MetaItem.new({
            type = 7,
            new = "brand_new",
            fields = 99,
            _parse_k = "ok",
            flags = { true },
            attrs = { atk = 10, type = 11, new = 12 },
            bool_flags = { new = true, type = false },
        })
        assert.equals(7, item.type)
        assert.equals("brand_new", item.new)
        assert.equals(99, item.fields)
        assert.equals("ok", item._parse_k)
        assert.equals(11, item.attrs.type)
        assert.equals(12, item.attrs.new)
        assert.is_true(item.bool_flags.new)
        assert.is_false(item.bool_flags.type)
        item.bool_flags["_check_k"] = true
        item.bool_flags["_value_schema"] = false
        assert.is_true(item.bool_flags["_check_k"])
        assert.is_false(item.bool_flags["_value_schema"])
        -- repeated bool 2 参/3 参插入 false 正常支持
        orm.insert(item.flags, false)
        orm.insert(item.flags, 1, false)
        assert.are.same({ false, true, false }, orm.export(item.flags))
        local ok_d, ok_p = orm.commit_mongo(item, { plain = true })
        assert.is_true(ok_d)
        assert.are.same({ false, true, false }, ok_p["$set"].flags)
    end)

    it("proto2lua 拦截重复字段名、重复 tag、同/跨文件重名消息、扁平化嵌套重名与非法 map 键类型", function()
        local tmp_dir = os.tmpname()
        os.remove(tmp_dir)
        assert(os.execute(string.format('mkdir -p "%s"', tmp_dir)))
        finally(function()
            os.execute(string.format('rm -rf "%s"', tmp_dir))
        end)

        local dup_cases = {
            -- 重复字段名
            {
                ["a.proto"] = [[
syntax = "proto3";
message DupField {
    int32 id = 1;
    string id = 2;
}
]],
            },
            -- 重复字段 tag
            {
                ["a.proto"] = [[
syntax = "proto3";
message DupTag {
    int32 a = 1;
    int32 b = 1;
}
]],
            },
            -- 同文件重名顶层消息
            {
                ["a.proto"] = [[
syntax = "proto3";
message SameMsg { int32 a = 1; }
message SameMsg { int32 b = 1; }
]],
            },
            -- 扁平化嵌套消息重名（先顶层后嵌套）
            {
                ["a.proto"] = [[
syntax = "proto3";
message Foo_Bar { int32 a = 1; }
message Foo {
    message Bar { int32 b = 1; }
    int32 x = 1;
}
]],
            },
            -- 扁平化嵌套消息重名（先嵌套后顶层）
            {
                ["a.proto"] = [[
syntax = "proto3";
message Foo {
    message Bar { int32 b = 1; }
    int32 x = 1;
}
message Foo_Bar { int32 a = 1; }
]],
            },
            -- 跨文件重名消息
            {
                ["a.proto"] = [[
syntax = "proto3";
message CrossDup { int32 a = 1; }
]],
                ["b.proto"] = [[
syntax = "proto3";
message CrossDup { int32 b = 1; }
]],
            },
            -- 非法 map 键类型
            {
                ["a.proto"] = [[
syntax = "proto3";
message BadMapKey {
    map<bool, int32> m = 1;
}
]],
            },
        }

        for idx, files in ipairs(dup_cases) do
            local case_dir = tmp_dir .. "/dup_" .. idx
            assert(os.execute(string.format('mkdir -p "%s"', case_dir)))
            for fname, src in pairs(files) do
                local fh = assert(io.open(case_dir .. "/" .. fname, "w"))
                fh:write(src)
                fh:close()
            end
            local ok_run = os.execute(string.format(
                'lua tools/proto2lua.lua "%s/out.lua" "%s" >/dev/null 2>&1',
                case_dir,
                case_dir
            ))
            assert.is_falsy(ok_run, "应拒绝非法重名/map 键 case #" .. idx)
        end
    end)
end)
