-- scripts/tests/shot_3d_nightmarket_stall.lua
-- 3D 验收截图脚本 2：夜晚烤冷面 Lv1 摊 + 炭火暖光 + 铁板炊烟 + 3D 排队顾客点单气泡 + "+¥15" 飘字
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("nightmarket_stall") == true)
        V.assert(ok, "nightmarket_stall preset setup failed")

        local playerNode = V.assertNodeExists("Player", "CharacterComponent")
        V.assertNodeExists("StreetLights")
        V.assertNodeExists("PlayerUpgrades")
        V.assertNodeExists("Stall_Lv1_Cart")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local hud = root:FindById("minimalHudSafeArea")
            V.assert(hud ~= nil and hud:IsVisible(), "minimalHudSafeArea must be visible")
            local actBtn = root:FindById("hudContextActionBtn")
            V.assert(actBtn ~= nil and actBtn:IsVisible(), "context action button must be visible at grill")
        end

        if playerNode ~= nil then
            V.assertInRange(playerNode.position.y, -0.05, 0.55, "Player grounded at nightmarket_stall")
        end
    end)
end
