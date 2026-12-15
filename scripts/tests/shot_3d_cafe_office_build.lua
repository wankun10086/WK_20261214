-- scripts/tests/shot_3d_cafe_office_build.lua
-- 3D 验收截图脚本 4：极光咖啡馆 & 无顶矮墙 3D 孵化楼 101 45° 俯视建造态 + 发光槽位 + 周子杰 [Bug] 气泡
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("cafe_office_build") == true)
        V.assert(ok, "cafe_office_build preset setup failed")

        local playerNode = V.assertNodeExists("Player", "CharacterComponent")
        V.assertNodeExists("StreetLights")
        V.assertNodeExists("PlayerUpgrades")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local hud = root:FindById("minimalHudSafeArea")
            V.assert(hud ~= nil and hud:IsVisible(), "minimalHudSafeArea must be visible on cafe_office_build")
            local actBtn = root:FindById("hudContextActionBtn")
            V.assert(actBtn ~= nil and actBtn:IsVisible(), "Bug fix context button must be visible")
        end

        if playerNode ~= nil then
            V.assertInRange(playerNode.position.y, -0.05, 0.55, "Player grounded in office 101")
        end
    end)
end
