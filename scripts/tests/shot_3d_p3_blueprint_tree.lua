-- scripts/tests/shot_3d_p3_blueprint_tree.lua
-- Phase 3 验收截图 6：复活的经营蓝图科技树子页（手账内「时代风口词条盘 | 经营蓝图树」二级切换）
local UI = require("urhox-libs/UI")
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local api = rawget(_G, "__BOT_API")
        V.assert(type(api) == "table" and type(api.OpenBlueprintTree) == "function", "OpenBlueprintTree hook must exist")
        local ok, msg = api.OpenBlueprintTree()
        V.assert(ok == true, "OpenBlueprintTree must succeed: " .. tostring(msg))

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local subSyn = root:FindById("life_subtab_synergy")
            local subTree = root:FindById("life_subtab_blueprint")
            V.assert(subSyn ~= nil and subSyn:IsVisible(), "life_subtab_synergy must be visible")
            V.assert(subTree ~= nil and subTree:IsVisible(), "life_subtab_blueprint must be visible")
        end
    end)
end
