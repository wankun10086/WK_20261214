-- scripts/tests/shot_3d_s2_ai_phone.lua
-- Sprint 2 验收截图 2：右侧滑入 348dp 2023 5G AI 时代手机 + 冰青 AI 自动替回开关 + 左侧透出 3D 街区
local UI = require("urhox-libs/UI")
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local api = rawget(_G, "__BOT_API")
        V.assert(type(api) == "table" and type(api.OpenAiPhone2023) == "function", "OpenAiPhone2023 hook must exist")
        local ok = api.OpenAiPhone2023()
        V.assert(ok == true, "OpenAiPhone2023 must succeed")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local aiToggle = root:FindById("phone_toggle_ai_reply")
            V.assert(aiToggle ~= nil and aiToggle:IsVisible(), "phone_toggle_ai_reply must be visible on 2023 phone")
        end
    end)
end
