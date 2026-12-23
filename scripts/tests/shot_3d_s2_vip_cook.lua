-- scripts/tests/shot_3d_s2_vip_cook.lua
-- Sprint 2 验收截图 4：铁板「以做代说」VIP 林默现场 + 金色脉冲特供高亮（「多加一颗蛋 · 免单」）+ 120° 弧形火候环
local UI = require("urhox-libs/UI")
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local api = rawget(_G, "__BOT_API")
        V.assert(type(api) == "table" and type(api.SetupVipSilentCook) == "function", "SetupVipSilentCook hook must exist")
        local ok = api.SetupVipSilentCook("linmo")
        V.assert(ok == true, "SetupVipSilentCook('linmo') must succeed")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local cookBar = root:FindById("hudCookCraftBar")
            V.assert(cookBar ~= nil and cookBar:IsVisible(), "hudCookCraftBar must be visible")
            local vipBanner = root:FindById("hudCookVipBanner")
            V.assert(vipBanner ~= nil and vipBanner:IsVisible(), "hudCookVipBanner must be visible for Lin Mo VIP cook")
            local btnTop = root:FindById("hud_cook_btn_topping")
            V.assert(btnTop ~= nil and btnTop:IsVisible(), "hud_cook_btn_topping must be visible")
        end
    end)
end
