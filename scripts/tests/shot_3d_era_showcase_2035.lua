-- scripts/tests/shot_3d_era_showcase_2035.lua
-- 篇章实拍 6：2035《晨曦南门纪念公园》修缮红砖拱门回归 + 黄金破晓晨曦逆光 + 银杏花树林荫大道
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = rawget(_G, "__TEST_SETUP_3D_VIEW")
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("era_showcase_2035") == true)
        V.assert(ok, "era_showcase_2035 setup failed")
        V.assertNodeExists("Player", "CharacterComponent")

        local api = rawget(_G, "__BOT_API")
        if type(api) == "table" and type(api.GetSnapshot) == "function" then
            local snap = api.GetSnapshot()
            local vs = type(snap) == "table" and snap.visualSync or nil
            V.assert(type(vs) == "table" and vs.chapterBucket == 2035, "chapterBucket must be 2035")
            V.assert(type(vs) == "table" and vs.classicArchEnabled == true, "classic red-brick arch must return in 2035")
        end
    end)
end
