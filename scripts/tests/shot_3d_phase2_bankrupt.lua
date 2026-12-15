-- scripts/tests/shot_3d_phase2_bankrupt.lua
-- Phase 2 3D 验收截图 3：孵化楼 101 破产查封 3D 红底封条 + 顶部债务徽章 + 门牌东山再起交互
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("phase2_office_bankrupt") == true)
        V.assert(ok, "phase2_office_bankrupt preset setup failed")

        local sealNode = V.assertNodeExists("Office_BankruptcySeal")
        V.assert(sealNode ~= nil and sealNode:IsEnabled(), "Office_BankruptcySeal 3D node must be enabled")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local runwayBtn = root:FindById("hud_btn_runway")
            V.assert(runwayBtn ~= nil and runwayBtn:IsVisible(), "bankrupt debt badge must be visible")
        end
    end)
end
