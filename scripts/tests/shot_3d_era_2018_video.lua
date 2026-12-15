-- scripts/tests/shot_3d_era_2018_video.lua
-- 3D 验收截图脚本 5：跨年 2018 十字路口实景（五彩彩车 + 补光灯 + 探店博主阿柒 + 2018 时代头条）
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("era_2018_video") == true)
        V.assert(ok, "era_2018_video preset setup failed")

        local playerNode = V.assertNodeExists("Player", "CharacterComponent")
        V.assertNodeExists("StreetLights")
        local era2018 = V.assertNodeExists("Era_2018_ShortVideo")
        V.assert(era2018 ~= nil and era2018:IsEnabled(), "Era_2018_ShortVideo must be enabled")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local banner = root:FindById("modalEraBanner")
            V.assert(banner ~= nil and banner:IsVisible(), "modalEraBanner must be visible on era_2018_video")
        end

        if playerNode ~= nil then
            V.assertInRange(playerNode.position.y, -0.05, 0.55, "Player grounded at 2018 crossroads")
        end
    end)
end
