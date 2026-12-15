-- scripts/tests/shot_3d_phase3_era_2020.lua
-- Phase 3 3D 验收截图 1：2020 韧性年代实景（新能源充电桩 + 社区团购自提点 + 2020 时代 LED 巨幕）
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("phase3_era_2020") == true)
        V.assert(ok, "phase3_era_2020 preset setup failed")

        local g2020 = V.assertNodeExists("Era_2020_Resilience")
        V.assert(g2020 ~= nil and g2020:IsEnabled(), "Era_2020_Resilience must be enabled")
        local led2020 = V.assertNodeExists("LedPanel_2020")
        V.assert(led2020 ~= nil and led2020:IsEnabled(), "LedPanel_2020 must be enabled")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
    end)
end
