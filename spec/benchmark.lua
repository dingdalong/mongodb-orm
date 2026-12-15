-- 性能与内存基准测试（100 / 1000 / 10000 物品规模）
-- 运行方式：lua spec/benchmark.lua

local script_path = debug.getinfo(1, "S").source:sub(2)
local script_dir = script_path:match("(.*/)") or "./"
package.path = script_dir .. "../?.lua;" .. script_dir .. "../?/init.lua;" .. package.path

local orm = require "orm"
local schema = require "spec.schema"

local function build_plain_bag(n)
    local res = {}
    for i = 1, n do
        res[tostring(10000 + i)] = {
            res_id = 10000 + i,
            res_size = i,
        }
    end
    return {
        res_type = 1,
        res = res,
    }
end

local function approx_bytes(v)
    local t = type(v)
    if t == "string" then
        return #v + 5
    elseif t == "number" then
        return 8
    elseif t == "boolean" then
        return 1
    elseif t == "table" then
        local total = 5
        for k, val in pairs(v) do
            total = total + #tostring(k) + 2 + approx_bytes(val)
        end
        return total
    end
    return 0
end

local function full_gc_kb()
    collectgarbage("collect")
    collectgarbage("collect")
    return collectgarbage("count")
end

local function bench_scale(n)
    local base_kb = full_gc_kb()
    local plain_copy = build_plain_bag(n)
    local plain_kb = full_gc_kb() - base_kb
    plain_copy = nil

    local raw = build_plain_bag(n)
    base_kb = full_gc_kb()
    local t0 = os.clock()
    local bag = schema.bag.new(raw)
    local create_ms = (os.clock() - t0) * 1000
    raw = nil
    local orm_kb = full_gc_kb() - base_kb + plain_kb

    local mod_iters = 1000
    t0 = os.clock()
    for i = 1, mod_iters do
        local key = 10000 + ((i - 1) % n) + 1
        bag.res[key].res_size = bag.res[key].res_size + 1
    end
    local mod_us = ((os.clock() - t0) * 1e6) / mod_iters
    orm.clear_dirty(bag)

    local delta_iters = n >= 10000 and 50 or 200
    local sample_patch
    t0 = os.clock()
    for i = 1, delta_iters do
        local key = 10000 + ((i - 1) % n) + 1
        bag.res[key].res_size = bag.res[key].res_size + 1
        local _, patch = orm.commit_mongo(bag, { plain = true })
        sample_patch = patch
    end
    local delta_us = ((os.clock() - t0) * 1e6) / delta_iters
    local delta_bytes = approx_bytes(sample_patch)

    local export_iters = n >= 10000 and 5 or 20
    local sample_full
    t0 = os.clock()
    for _ = 1, export_iters do
        sample_full = orm.export(bag)
    end
    local export_ms = ((os.clock() - t0) * 1000) / export_iters
    local full_bytes = approx_bytes(sample_full)

    sample_full = nil
    sample_patch = nil
    t0 = os.clock()
    collectgarbage("collect")
    local gc_ms = (os.clock() - t0) * 1000

    print(string.format(
        "| %6d | %7.1f KB | %8.1f KB (%.2fx) | %6.2f ms | %5.2f us | %7.2f us | %6.2f ms | %5.2f ms | %4d B vs %7d B |",
        n,
        plain_kb,
        orm_kb,
        plain_kb > 0 and (orm_kb / plain_kb) or 0,
        create_ms,
        mod_us,
        delta_us,
        export_ms,
        gc_ms,
        delta_bytes,
        full_bytes
    ))

    bag = nil
end

print("mongodb-orm benchmark (" .. _VERSION .. ")")
print("|  Items |  Plain Mem |          ORM Mem |   Create | Mod/op |  Delta(1) |   Export | GC Pause |  Delta vs Full Size |")
print("|-------:|-----------:|-----------------:|---------:|-------:|----------:|---------:|---------:|--------------------:|")
bench_scale(100)
bench_scale(1000)
bench_scale(10000)
