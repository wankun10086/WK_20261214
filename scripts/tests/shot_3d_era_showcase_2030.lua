-- scripts/tests/shot_3d_era_showcase_2030.lua
-- 篇章实拍 5：2030《近未来智慧生态连廊》独立舞台 + 无人机航道 + 玻璃珍藏 2015 老推车 + 暮紫玫瑰金黄昏
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = rawget(_G, "__TEST_SETUP_3D_VIEW")
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("era_showcase_2030") == true)
        V.assert(ok, "era_showcase_2030 setup failed")
        V.assertNodeExists("Player", "CharacterComponent")

        local api = rawget(_G, "__BOT_API")
        if type(api) == "table" and type(api.GetSnapshot) == "function" then
            local snap = api.GetSnapshot()
            local vs = type(snap) == "table" and snap.visualSync or nil
            V.assert(type(vs) == "table" and vs.chapterBucket == 2030, "chapterBucket must be 2030")
            V.assert(type(vs) == "table" and vs.classicArchEnabled == false, "classic red-brick arch must be hidden in 2030")
        end
    end)
end
