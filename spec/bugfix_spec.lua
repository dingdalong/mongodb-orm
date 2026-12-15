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
end)
