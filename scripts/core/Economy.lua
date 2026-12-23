--- 统一跨年代经济缩放模块（2015 年恒为 1.0，后续年代平滑跟随 era_2015_2035.lua CPI 曲线）
--- 供 StallService、StartupService、QuestManager、CommissionScheduler 与 UI 动态价格共用
--- 纯 Lua 5.4，零 3D/UI 引擎依赖
local GameState = require("core.GameState")

---@class Economy
local Economy = {}

--- 平滑压平的跨年代日结折算倍率（2015 年保持 6.0，抑制 2030+ 原 80x 通胀至合理 22x，同时保留时代跃迁感）
---@param year integer|nil
---@return number
function Economy.GetDaySettlementMult(year)
    local y = math.floor(GameState.SafeNum(year, GameState.START_YEAR))
    if y <= 2011 then return 4.5 end
    if y <= 2014 then return 5.2 end
    if y <= 2017 then return 6.0 end
    if y <= 2019 then return 9.5 end
    if y <= 2022 then return 12.0 end
    if y <= 2029 then return 16.0 end
    return 22.0
end

--- 获取指定年份的 CPI 基准系数（2015 年恒为 1.0）
---@param year integer|nil
---@return number
function Economy.GetYearCPI(year)
    local y = math.floor(GameState.SafeNum(year, GameState.START_YEAR))
    if y <= GameState.START_YEAR then
        return 1.0
    end
    local yd = GameState.GetYearInfo(y)
    local cpi = GameState.SafeNum(yd and yd.cpi, 1.03 ^ (y - GameState.START_YEAR))
    return math.max(1.0, cpi)
end

--- 获取指定年份与类别的缩放倍率
--- kind: "cost"（默认，设施/雇佣成本）| "reward"（委托与事件奖励）| "salary"（薪资与人工燃烧率）
---@param year integer|nil
---@param kind? "cost"|"reward"|"salary"
---@return number
function Economy.GetScaleFactor(year, kind)
    local y = math.floor(GameState.SafeNum(year, GameState.START_YEAR))
    if y <= GameState.START_YEAR then
        return 1.0
    end
    local cpi = Economy.GetYearCPI(y)
    if kind == "reward" then
        -- 奖励略快于物价温和抬升，保持中后期委托与事件的体感价值
        return 1.0 + (cpi - 1.0) * 1.6
    elseif kind == "salary" then
        return cpi
    end
    return cpi
end

--- 按年代缩放金额（2015 年返回原值，保障第 1 章与既有引导数值稳定）
---@param baseAmount number
---@param year integer|nil
---@param kind? "cost"|"reward"|"salary"
---@return number
function Economy.Scale(baseAmount, year, kind)
    local base = GameState.SafeNum(baseAmount, 0.0)
    if base == 0.0 then
        return 0.0
    end
    local factor = Economy.GetScaleFactor(year, kind)
    if math.abs(factor - 1.0) < 0.0001 then
        return math.floor(base + 0.5) + 0.0
    end
    local raw = base * factor
    local absRaw = math.abs(raw)
    local sign = raw < 0.0 and -1.0 or 1.0
    if absRaw >= 1000.0 then
        return sign * (math.floor(absRaw / 10.0 + 0.5) * 10.0)
    end
    return sign * math.floor(absRaw + 0.5)
end

return Economy
