-- scripts/tests/shot_3d_phase3_stall_lv4.lua
-- Phase 3 3D 验收截图 2：Lv4 临街玻璃门实体小店 + Lv3 露天餐座 + 2023 夜市烟火霓虹门头
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("phase3_stall_lv4") == true)
        V.assert(ok, "phase3_stall_lv4 preset setup failed")

        local lv4Node = V.assertNodeExists("Stall_Lv4_Shop")
        local lv3Node = V.assertNodeExists("Stall_Lv3_Patio")
        V.assert(lv4Node ~= nil and lv4Node:IsEnabled(), "Stall_Lv4_Shop must be enabled")
        V.assert(lv3Node ~= nil and lv3Node:IsEnabled(), "Stall_Lv3_Patio must remain active on Lv4")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
    end)
end
