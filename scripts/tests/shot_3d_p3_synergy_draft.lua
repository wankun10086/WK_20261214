-- scripts/tests/shot_3d_p3_synergy_draft.lua
-- Phase 3 验收截图 1：时代风口三选一轻肉鸽发牌弹窗与闪金飞轮激活预告
local UI = require("urhox-libs/UI")
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local api = rawget(_G, "__BOT_API")
        V.assert(type(api) == "table" and type(api.OpenSynergyDraft) == "function", "OpenSynergyDraft hook must exist")
        local ok, msg = api.OpenSynergyDraft()
        V.assert(ok == true, "OpenSynergyDraft must succeed: " .. tostring(msg))

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local modal = root:FindById("modalSynergyDraft")
            V.assert(modal ~= nil and modal:IsVisible(), "modalSynergyDraft must be visible")
            local opt1 = root:FindById("synergy_draft_opt_1")
            local opt2 = root:FindById("synergy_draft_opt_2")
            local opt3 = root:FindById("synergy_draft_opt_3")
            V.assert(opt1 ~= nil and opt1:IsVisible(), "synergy_draft_opt_1 must be visible")
            V.assert(opt2 ~= nil and opt2:IsVisible(), "synergy_draft_opt_2 must be visible")
            V.assert(opt3 ~= nil and opt3:IsVisible(), "synergy_draft_opt_3 must be visible")
        end
    end)
end
