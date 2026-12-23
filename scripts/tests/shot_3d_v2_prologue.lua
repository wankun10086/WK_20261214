-- scripts/tests/shot_3d_v2_prologue.lua
-- Stage 3 验收截图：2026 深夜旧手机倒带 4 拍电影序幕剧场（第 1 拍对白 + 内心独白 + 宽银幕黑边）
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local okView = type(setupFn) == "function" and (setupFn("nightmarket_stall") == true)
        V.assert(okView, "nightmarket_stall backdrop setup failed")

        local api = _G.__BOT_API
        V.assert(type(api) == "table" and type(api.OpenPrologueTheater) == "function", "OpenPrologueTheater hook must exist")
        local opened = api.OpenPrologueTheater({ showBeats = true })
        V.assert(opened == true, "Prologue theater must open")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local bar = root:FindById("theater_dialogue_bar")
            V.assert(bar ~= nil and bar:IsVisible(), "theater_dialogue_bar must be visible")
        end
    end)
end
