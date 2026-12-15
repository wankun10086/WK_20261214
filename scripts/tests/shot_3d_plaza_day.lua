-- scripts/tests/shot_3d_plaza_day.lua
-- 3D 验收截图脚本 1：2015 白天大学南门毕业广场 + 右侧极简建档浮层
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("plaza_day") == true)
        V.assert(ok, "plaza_day preset setup failed")

        local playerNode = V.assertNodeExists("Player", "CharacterComponent")
        V.assertNodeExists("StaticWorld")
        V.assertNodeExists("StreetLights")
        V.assertNodeExists("EraProps")
        V.assertNodeExists("SouthGateArch")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local qs = root:FindById("quickStartOverlay")
            V.assert(qs ~= nil and qs:IsVisible(), "quickStartOverlay must be visible on plaza_day")
        end

        if playerNode ~= nil then
            V.assertInRange(playerNode.position.y, -0.05, 0.55, "Player grounded on plaza_day")
        end
    end)
end
