-- scripts/tests/shot_3d_s2_red_slash.lua
-- Sprint 2 验收截图 3：去盗脸核心群像谈判（阿柒 50 万 MCN 违约金）+ 第 3 轮米纸合同 0.25s 朱砂红杠划条款
local UI = require("urhox-libs/UI")
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local api = rawget(_G, "__BOT_API")
        V.assert(type(api) == "table" and type(api.OpenNegotiationContract) == "function", "OpenNegotiationContract hook must exist")
        local ok = api.OpenNegotiationContract("neg_2018_mcn_split")
        V.assert(ok == true, "OpenNegotiationContract must open negotiation round 3")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local clause1 = root:FindById("neg_clause_1")
            V.assert(clause1 ~= nil and clause1:IsVisible(), "neg_clause_1 must be visible on contract stage")
        end
    end)
end
