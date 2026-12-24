-- scripts/tests/shot_3d_era_showcase_2023.lua
-- 篇章实拍 4：2023《科技园玻璃幕墙算力中庭》独立舞台（隐藏红砖门）+ 凛冽冷白冰青科技光影
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = rawget(_G, "__TEST_SETUP_3D_VIEW")
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("era_showcase_2023") == true)
        V.assert(ok, "era_showcase_2023 setup failed")
        V.assertNodeExists("Player", "CharacterComponent")

        local api = rawget(_G, "__BOT_API")
        if type(api) == "table" and type(api.GetSnapshot) == "function" then
            local snap = api.GetSnapshot()
            local vs = type(snap) == "table" and snap.visualSync or nil
            V.assert(type(vs) == "table" and vs.chapterBucket == 2023, "chapterBucket must be 2023")
            V.assert(type(vs) == "table" and vs.classicArchEnabled == false, "classic red-brick arch must be hidden in 2023")
        end
    end)
end
