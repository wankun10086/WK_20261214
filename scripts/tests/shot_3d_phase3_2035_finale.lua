-- scripts/tests/shot_3d_phase3_2035_finale.lua
-- Phase 3 3D 验收截图 4：2035 毕业 20 周年终局盛典 + 2035 终局平行人生档案小票弹窗
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("phase3_2035_finale") == true)
        V.assert(ok, "phase3_2035_finale preset setup failed")

        local g2030 = V.assertNodeExists("Era_2030_NearFuture")
        local g2035 = V.assertNodeExists("Era_2035_Anniversary")
        V.assert(g2030 ~= nil and g2030:IsEnabled(), "Era_2030_NearFuture must be enabled in 2035")
        V.assert(g2035 ~= nil and g2035:IsEnabled(), "Era_2035_Anniversary must be enabled in 2035")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        local modal = root:FindById("endingReceiptModalRoot")
        V.assert(modal ~= nil and modal:IsVisible(), "2035 EndingReceiptModal must be visible")
    end)
end
