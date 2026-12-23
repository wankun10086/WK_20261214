-- scripts/tests/shot_3d_v2_memoir_fates.lua
-- Stage 3 验收截图：2035 终局时光纪念册第 2 页「群像命运」
local UI = require("urhox-libs/UI")
local V = _G.V

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local setupFn = _G.__TEST_SETUP_3D_VIEW
        V.assert(type(setupFn) == "function", "__TEST_SETUP_3D_VIEW must exist")
        local okView = type(setupFn) == "function" and (setupFn("phase3_2035_finale") == true)
        V.assert(okView, "phase3_2035_finale setup failed")
    end)

    V.atFrame(25, function()
        local api = _G.__BOT_API
        V.assert(type(api) == "table" and type(api.OpenEndingMemoirTab) == "function", "OpenEndingMemoirTab hook must exist")
        local okTab = api.OpenEndingMemoirTab("fates")
        V.assert(okTab == true, "OpenEndingMemoirTab('fates') must succeed")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local modal = root:FindById("endingReceiptModalRoot")
            V.assert(modal ~= nil and modal:IsVisible(), "endingReceiptModalRoot must be visible")
        end
    end)
end
