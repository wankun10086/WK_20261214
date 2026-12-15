-- scripts/tests/shot_3d_stall_upgrade.lua
-- 3D 验收截图脚本 3：夜市 Lv2 霓虹灯牌防雨棚 + 3D 兼职学弟帮工 + 脚底 3D 任务导航箭头 + 左上追踪卡
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("stall_upgrade") == true)
        V.assert(ok, "stall_upgrade preset setup failed")

        local playerNode = V.assertNodeExists("Player", "CharacterComponent")
        V.assertNodeExists("StreetLights")
        local lv2Node = V.assertNodeExists("Stall_Lv2_Neon")
        V.assert(lv2Node ~= nil and lv2Node:IsEnabled(), "Stall_Lv2_Neon must be enabled")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local tracker = root:FindById("hudQuestTracker")
            V.assert(tracker ~= nil and tracker:IsVisible(), "hudQuestTracker must be visible on stall_upgrade")
        end

        if playerNode ~= nil then
            V.assertInRange(playerNode.position.y, -0.05, 0.55, "Player grounded on stall_upgrade")
        end
    end)
end
