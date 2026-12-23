-- scripts/tests/shot_3d_v2_life_dossier.lua
-- Stage 3 验收截图：人生手账杂志风 NPC 人物志（圆头像裁剪 + 好感/信任双进度条 + 秘密碎片 + 剧场入口）
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local okView = type(setupFn) == "function" and (setupFn("phase3_era_2023_opc") == true)
        V.assert(okView, "phase3_era_2023_opc setup failed")

        local api = _G.__BOT_API
        V.assert(type(api) == "table" and type(api.OpenLifeDossier) == "function", "OpenLifeDossier hook must exist")
        local opened = api.OpenLifeDossier()
        V.assert(opened == true, "Life dossier modal must open")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local tabSocial = root:FindById("life_tab_social")
            V.assert(tabSocial ~= nil and tabSocial:IsVisible(), "life_tab_social must be visible")
        end
    end)
end
