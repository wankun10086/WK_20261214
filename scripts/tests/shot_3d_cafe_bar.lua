-- scripts/tests/shot_3d_cafe_bar.lua
-- 3D 验收截图脚本：极光咖啡馆露天吧台 HeroPropAnchor_CafeBar 近景检查
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local ok = type(setupFn) == "function" and (setupFn("cafe_bar_closeup") == true)
        V.assert(ok, "cafe_bar_closeup preset setup failed")

        local cafeNode = V.assertNodeExists("AuroraCafe")
        V.assertNodeExists("HeroPropAnchor_CafeBar")
        local heroMesh = cafeNode ~= nil and cafeNode:GetChild("HeroModelMesh", true) or nil
        V.assert(heroMesh ~= nil and heroMesh:IsEnabled(), "CafeBar HeroModelMesh must be mounted and enabled")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
    end)
end
