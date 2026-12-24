-- scripts/tests/shot_3d_era_showcase_2020.lua
-- 篇章实拍 3：2020《细雨老小区保供街角》独立舞台（隐藏红砖门）+ 冷蓝雨夜暖橘孤光 + 口罩人群
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = rawget(_G, "__TEST_SETUP_3D_VIEW")
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("era_showcase_2020") == true)
        V.assert(ok, "era_showcase_2020 setup failed")
        V.assertNodeExists("Player", "CharacterComponent")

        local api = rawget(_G, "__BOT_API")
        if type(api) == "table" and type(api.GetSnapshot) == "function" then
            local snap = api.GetSnapshot()
            local vs = type(snap) == "table" and snap.visualSync or nil
            V.assert(type(vs) == "table" and vs.chapterBucket == 2020, "chapterBucket must be 2020")
            V.assert(type(vs) == "table" and vs.classicArchEnabled == false, "classic red-brick arch must be hidden in 2020")
        end
    end)
end
