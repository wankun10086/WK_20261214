-- scripts/tests/shot_3d_s2_synergy_deck.lua
-- Sprint 2 验收截图 1：时代风口词条盘（4-6格肉鸽构筑 + 飞轮连乘 + 不可卸下红锁灵魂伤疤栏）
local UI = require("urhox-libs/UI")
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local api = rawget(_G, "__BOT_API")
        V.assert(type(api) == "table" and type(api.OpenSynergyDeck) == "function", "OpenSynergyDeck hook must exist")
        local ok = api.OpenSynergyDeck()
        V.assert(ok == true, "OpenSynergyDeck must succeed")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local slot1 = root:FindById("synergy_slot_1")
            V.assert(slot1 ~= nil and slot1:IsVisible(), "synergy_slot_1 must be visible")
            local scars = root:FindById("synergy_scars_box")
            V.assert(scars ~= nil and scars:IsVisible(), "synergy_scars_box must be visible")
        end
    end)
end
