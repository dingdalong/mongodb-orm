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
end)
