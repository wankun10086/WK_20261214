-- scripts/tests/shot_3d_s2_thermal_receipt.lua
-- Sprint 2 验收截图 7：毒舌平行人生热敏超市小票（锯齿边 + 骚操作账单 + 全服占比 + 倾斜朱砂毒舌红章 + 条形码）
local UI = require("urhox-libs/UI")
---@type any
local V = rawget(_G, "V")

if type(V) == "table" and type(V.atFrame) == "function" then
    V.atFrame(15, function()
        local api = rawget(_G, "__BOT_API")
        V.assert(type(api) == "table" and type(api.OpenThermalReceipt) == "function", "OpenThermalReceipt hook must exist")
        local ok = api.OpenThermalReceipt()
        V.assert(ok == true, "OpenThermalReceipt must open thermal receipt tab")

        local root = UI.GetRoot()
        V.assert(root ~= nil, "UI root must exist")
        if root ~= nil then
            local modal = root:FindById("endingReceiptModalRoot")
            V.assert(modal ~= nil and modal:IsVisible(), "endingReceiptModalRoot must be visible")
            local thermalTab = root:FindById("receipt_btn_thermal")
            V.assert(thermalTab ~= nil and thermalTab:IsVisible(), "receipt_btn_thermal tab button must be visible")
        end
    end)
end
