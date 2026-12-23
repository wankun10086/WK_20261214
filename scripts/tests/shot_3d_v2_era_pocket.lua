-- scripts/tests/shot_3d_v2_era_pocket.lua
-- Stage 3 验收截图：时代口袋手机（时代外框 + 热搜/朋友圈/私人来信 + 蝴蝶回响徽章）
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local okView = type(setupFn) == "function" and (setupFn("phase3_era_2020") == true)
        V.assert(okView, "phase3_era_2020 setup failed")

        local api = _G.__BOT_API
        V.assert(type(api) == "table" and type(api.OpenEraPocket) == "function", "OpenEraPocket hook must exist")
        local opened = api.OpenEraPocket()
        V.assert(opened == true, "Era pocket phone modal must open")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local modalRoot = root:FindById("interactiveNarrativeModalRoot")
            V.assert(modalRoot ~= nil and modalRoot:IsVisible(), "interactiveNarrativeModalRoot must be visible")
        end
    end)
end
