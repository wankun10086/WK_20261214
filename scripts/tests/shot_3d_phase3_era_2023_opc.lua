-- scripts/tests/shot_3d_phase3_era_2023_opc.lua
-- Phase 3 3D 验收截图 3：2023 AI 纪元 · 灵犀 AI 一人公司 (OPC) + 孵化楼槽 4 全息终端点亮
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("phase3_era_2023_opc") == true)
        V.assert(ok, "phase3_era_2023_opc preset setup failed")

        local g2023 = V.assertNodeExists("Era_2023_AI_Revival")
        local slot4 = V.assertNodeExists("Office_SlotProp_4")
        V.assert(g2023 ~= nil and g2023:IsEnabled(), "Era_2023_AI_Revival must be enabled")
        V.assert(slot4 ~= nil and slot4:IsEnabled(), "Office_SlotProp_4 must be enabled")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
    end)
end
