-- scripts/tests/shot_3d_s2_ai_exposed.lua
-- Sprint 2 验收截图 5：2030 AI 替回当面拆穿核爆剧场（第 3 拍：苏念透明立绘 + 雪花灰 [2026残响 · 信号中断] + 0 HUD/气泡穿帮）
local UI = require("urhox-libs/UI")
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local api = rawget(_G, "__BOT_API")
        V.assert(type(api) == "table" and type(api.TriggerAiExposed2030) == "function", "TriggerAiExposed2030 hook must exist")
        local ok = api.TriggerAiExposed2030()
        V.assert(ok == true, "TriggerAiExposed2030 must open 2030 AI exposed theater")
    end)

    V.atFrame(24, function()
        local api = rawget(_G, "__BOT_API")
        local okClick = api ~= nil and type(api.ClickWidget) == "function" and api.ClickWidget("theater_dialogue_bar")
        V.assert(okClick == true, "Advance from beat 1 to beat 2")
    end)

    V.atFrame(32, function()
        local api = rawget(_G, "__BOT_API")
        local okClick = api ~= nil and type(api.ClickWidget) == "function" and api.ClickWidget("theater_dialogue_bar")
        V.assert(okClick == true, "Advance from beat 2 to beat 3 (Su Nian portrait + ghost_dead signal lost)")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local bar = root:FindById("theater_dialogue_bar")
            V.assert(bar ~= nil and bar:IsVisible(), "theater_dialogue_bar must be visible on beat 3")
        end
    end)
end
