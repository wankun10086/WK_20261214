-- scripts/tests/shot_3d_era_showcase_2015.lua
-- 篇章实拍 1：2015《大学城南门烟火夜市》独立舞台 + 钨丝琥珀暮紫光影 + 差异化人群
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = rawget(_G, "__TEST_SETUP_3D_VIEW")
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("era_showcase_2015") == true)
        V.assert(ok, "era_showcase_2015 setup failed")
        V.assertNodeExists("Player", "CharacterComponent")

        local api = rawget(_G, "__BOT_API")
        if type(api) == "table" and type(api.GetSnapshot) == "function" then
            local snap = api.GetSnapshot()
            local vs = type(snap) == "table" and snap.visualSync or nil
            V.assert(type(vs) == "table" and vs.chapterBucket == 2015, "chapterBucket must be 2015")
            V.assert(type(vs) == "table" and vs.classicArchEnabled == true, "classic red-brick arch must be enabled in 2015")
        end
    end)
end
