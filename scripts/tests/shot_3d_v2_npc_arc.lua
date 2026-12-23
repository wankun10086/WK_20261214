-- scripts/tests/shot_3d_v2_npc_arc.lua
-- Stage 3 验收截图：苏念个人多拍剧场第 2 拍（480x720 透明半身立绘 + 情绪背光 + 内心独白）
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local okView = type(setupFn) == "function" and (setupFn("nightmarket_stall") == true)
        V.assert(okView, "nightmarket_stall backdrop setup failed")

        local api = _G.__BOT_API
        V.assert(type(api) == "table" and type(api.OpenNpcArc) == "function", "OpenNpcArc hook must exist")
        local opened = api.OpenNpcArc("su_nian", { actOrSceneId = 1, showBeats = true })
        V.assert(opened == true, "Su Nian NPC arc theater must open")
    end)

    V.atFrame(25, function()
        local api = _G.__BOT_API
        -- 从第 1 拍（旁白）推进至第 2 拍（苏念真透明立绘登场 + 情绪背光 + 内心独白）
        local okClick = api ~= nil and type(api.ClickWidget) == "function" and api.ClickWidget("theater_dialogue_bar")
        V.assert(okClick == true, "Advance from beat 1 to beat 2 via theater_dialogue_bar")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local bar = root:FindById("theater_dialogue_bar")
            V.assert(bar ~= nil and bar:IsVisible(), "theater_dialogue_bar must remain visible on beat 2")
        end
    end)
end
