-- scripts/tests/shot_3d_phase2_termsheet.lua
-- Phase 2 3D 验收截图 2：孵化楼 101 跑道红警 + 顾明川 Term Sheet 3 选 1 融资博弈浮层
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("phase2_termsheet") == true)
        V.assert(ok, "phase2_termsheet preset setup failed")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local modal = root:FindById("modalTermSheet")
            V.assert(modal ~= nil and modal:IsVisible(), "modalTermSheet must be visible")
            local runwayBtn = root:FindById("hud_btn_runway")
            V.assert(runwayBtn ~= nil and runwayBtn:IsVisible(), "runway alert badge must be visible")
            local rejectBtn = root:FindById("ts_btn_reject_bootstrap")
            V.assert(rejectBtn ~= nil and rejectBtn:IsVisible(), "reject-to-bootstrap button must exist")
        end
    end)
end
