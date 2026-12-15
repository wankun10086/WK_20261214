-- scripts/tests/shot_3d_phase2_stall_lv3.lua
-- Phase 2 3D 验收截图 1：Lv3 夜市网红大排档（AI 主摊位 + 露天餐座地台 + 网红串灯 + 冰饮柜）
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("phase2_stall_lv3") == true)
        V.assert(ok, "phase2_stall_lv3 preset setup failed")

        local lv2Node = V.assertNodeExists("Stall_Lv2_Neon")
        local lv3Node = V.assertNodeExists("Stall_Lv3_Patio")
        V.assert(lv2Node ~= nil and lv2Node:IsEnabled(), "Stall_Lv2_Neon must remain active on Lv3")
        V.assert(lv3Node ~= nil and lv3Node:IsEnabled(), "Stall_Lv3_Patio must be enabled on Lv3")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
    end)
end
