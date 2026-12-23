-- scripts/tests/shot_3d_s1_cook_arc.lua
-- Sprint 1 验收大片：夜摊 120° 弧形火候环 + 3 键铁板手艺操作条（加料/刷酱/翻面）+ 15s 烟火 Fever 燃能条
local UI = require("urhox-libs/UI")
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = rawget(_G, "__TEST_SETUP_3D_VIEW")
        local api = rawget(_G, "__BOT_API")
        local ok = false
        if type(api) == "table" and type(api.TriggerCookStateForShot) == "function" then
            ok = api.TriggerCookStateForShot({ progress = 0.74, combo = 3, feverTimer = 12.4, stage = "flip" }) == true
        elseif type(setupFn) == "function" then
            ok = setupFn("cook_arc_demo") == true
        end
        V.assert(ok, "cook_arc_demo / TriggerCookStateForShot setup failed")

        V.assertNodeExists("Player", "CharacterComponent")
        V.assertNodeExists("Stall_Lv1_Cart")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local hud = root:FindById("minimalHudSafeArea")
            V.assert(hud ~= nil and hud:IsVisible(), "minimalHudSafeArea must be visible")

            local cookBar = root:FindById("hudCookCraftBar")
            V.assert(cookBar ~= nil and cookBar:IsVisible(), "hudCookCraftBar (3-key bar + fever) must be visible")

            local feverWrap = root:FindById("hudCookFeverWrap")
            V.assert(feverWrap ~= nil and feverWrap:IsVisible(), "hudCookFeverWrap must be visible")

            local btnTop = root:FindById("hud_cook_btn_topping")
            local btnSauce = root:FindById("hud_cook_btn_sauce")
            local btnFlip = root:FindById("hud_cook_btn_flip")
            V.assert(btnTop ~= nil and btnTop:IsVisible(), "hud_cook_btn_topping must be visible")
            V.assert(btnSauce ~= nil and btnSauce:IsVisible(), "hud_cook_btn_sauce must be visible")
            V.assert(btnFlip ~= nil and btnFlip:IsVisible(), "hud_cook_btn_flip must be visible")
        end
    end)
end
