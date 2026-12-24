-- ============================================================================
-- scripts/world/NpcAgentManager.lua
-- 赛道 C：3D 人物大重塑 — 10 位差异化核心具名 NPC + 10 套差异化立体路人/顾客模板 + 兼职 3D 帮工：
--   - 全部 10 位核心 NPC 拥有专属体型比例、发色重绘、3D 发型/头饰、风衣/裙摆/西装/围裙/马甲/围巾/领带/眼镜/背包/手持物，
--     与 2D 透明立绘 1:1 视觉呼应，彻底告别“千篇一律短发 T 恤克隆男孩”！
--   - 顾客/路人池支持 10 套差异化立体造型模板 + 2020 白色口罩/保供菜袋 + 林默/陆志远 VIP 专属造型，
--     通过 ApplyEraVisuals(year) 随 2015/2018/2020/2023/2030/2035 六大篇章自动换装！
--   - 严守同屏活跃 AnimatedModel <= 15 与 28m 自动休眠，所有 3D 挂件均带 NoStaticMerge 标签且零物理碰撞干扰。
-- ============================================================================

local PropBuilder = require("urhox-libs/Geometry/PropBuilder")
local GameConfig = require("config.GameConfig")
local MaterialLibrary = require("world.MaterialLibrary")
local PropFactory = require("world.PropFactory")

---@class CharacterSlotHandles
---@field outfitTarget CharacterOutfitTarget
---@field hairSlots { model: AnimatedModel, index: integer }[]
---@field shoeSlots { model: AnimatedModel, index: integer }[]

---@class NamedNpcAgent
---@field id string
---@field name string
---@field node Node
---@field modelNode Node
---@field baseModelScale Vector3
---@field bodyScale Vector3
---@field styleRoot Node
---@field stylePhase number
---@field slotHandles CharacterSlotHandles
---@field eraNodes table<string, Node>
---@field fsm AnimationStateMachine|nil
---@field accessoryNode Node|nil
---@field accessoryEnabled boolean
---@field homePos Vector3
---@field homeYaw number
---@field altPos Vector3|nil
---@field altYaw number|nil
---@field currentPos Vector3
---@field yaw number
---@field patrolPoints Vector3[]|nil
---@field patrolWaits number[]|nil
---@field patrolEnabled boolean
---@field patrolIndex integer
---@field patrolWait number
---@field patrolSpeed number
---@field patrolPausedForPlayer boolean
---@field patrolResumeTimer number
---@field chapterEnabled boolean
---@field visible boolean
---@field priority integer

---@class CustomerPoolAgent
---@field poolIndex integer
---@field id integer
---@field active boolean
---@field state string "idle"|"approaching"|"waiting"|"leaving"
---@field node Node
---@field modelNode Node
---@field baseModelScale Vector3
---@field styleRoot Node
---@field styleNodes table<string, Node>
---@field activeStyleKey string
---@field eraMaskNode Node|nil
---@field eraBagNode Node|nil
---@field slotHandles CharacterSlotHandles
---@field fsm AnimationStateMachine|nil
---@field outfitTarget CharacterOutfitTarget
---@field outfitMat Material
---@field bottomMat Material
---@field hairMat Material
---@field shoeMat Material
---@field templateIndex integer
---@field stylePhase number
---@field queueSlot integer
---@field waypoints Vector3[]
---@field wpIndex integer
---@field speed number
---@field order table|nil
---@field patience number
---@field maxPatience number
---@field isLinMo boolean
---@field vipId string|nil
---@field viralId string|nil
---@field viralDef table|nil
---@field leaveTimer number

---@class NpcAgentManagerInstance
---@field scene_ Scene
---@field root_ Node
---@field namedNpcs_ table<string, NamedNpcAgent>
---@field namedOrder_ string[]
---@field customers_ CustomerPoolAgent[]
---@field queueOccupancy_ (CustomerPoolAgent|nil)[]
---@field queueSlots_ Vector3[]
---@field helperNode_ Node|nil
---@field helperFsm_ AnimationStateMachine|nil
---@field helperActive_ boolean
---@field helperPos_ Vector3
---@field nextCustomerId_ integer
---@field cullTimer_ number
---@field activeSkeletonCount_ integer
---@field eraYear_ integer
---@field elapsed_ number
---@field lastExpiredCount_ integer
---@field lastExpiredOrders_ table[]
---@field lastExpiredLinMo_ boolean
---@field chenHired_ boolean
---@field linMoTopMat_ Material
---@field linMoBottomMat_ Material
---@field linMoHairMat_ Material
---@field linMoShoeMat_ Material
---@field luSuitTopMat_ Material
---@field luSuitBottomMat_ Material
---@field luHairMat_ Material
---@field luShoeMat_ Material
local NpcAgentManagerInstance = {}
NpcAgentManagerInstance.__index = NpcAgentManagerInstance

---@class NpcAgentManager
local NpcAgentManager = {}

---@type table<string, PropBuilderProp>
local stylePropCache_ = {}

-- 10 位核心 NPC 安全外移兜底配置（完全对齐 npcs_m0.lua，严禁落入任何实心建筑/家具碰撞盒）
local FALLBACK_NPCS = {
    { id = "lao_zhou", name = "老周", pos = { -12.5, 0.0, -18.0 }, alt_pos = { -10.4, 0.0, 14.0 }, yaw = 115.0, alt_yaw = -90.0, active_by_default = true, outfit_color = { 0.78, 0.68, 0.44 }, accessory = "tea_mug" },
    { id = "lao_chen", name = "老陈", pos = { -9.4, 0.0, -7.0 }, yaw = 180.0, active_by_default = true, outfit_color = { 0.15, 0.25, 0.42 }, accessory = "cap_clipboard", patrol_points = { { -9.4, 0.0, -7.0 }, { -10.2, 0.0, 13.0 } }, patrol_speed = 1.4 },
    { id = "mei_jie", name = "梅姐", pos = { -17.6, 0.0, 10.5 }, yaw = 90.0, active_by_default = true, outfit_color = { 0.76, 0.34, 0.42 }, accessory = "headscarf_spatula" },
    { id = "lin_mo", name = "林默", pos = { 0.0, 0.0, 19.0 }, alt_pos = { -15.0, 0.0, 3.0 }, yaw = 180.0, active_by_default = false, outfit_color = { 0.91, 0.93, 0.96 }, accessory = "laptop_bag" },
    { id = "a_qi", name = "阿柒", pos = { -22.2, 0.0, 14.5 }, yaw = 120.0, active_by_default = false, outfit_color = { 0.92, 0.48, 0.18 }, accessory = "ring_selfie", patrol_points = { { -22.2, 0.0, 14.5 }, { -13.6, 0.0, 4.6 } }, patrol_speed = 2.0 },
    { id = "su_nian", name = "苏念", pos = { -7.5, 0.0, -12.5 }, alt_pos = { -16.5, 0.0, 4.6 }, yaw = 140.0, alt_yaw = -120.0, active_by_default = true, outfit_color = { 0.93, 0.89, 0.82 }, accessory = "umbrella" },
    { id = "zhou_zijie", name = "周子杰", pos = { 13.5, 0.0, -4.0 }, alt_pos = { 16.0, 0.0, 8.5 }, yaw = -90.0, alt_yaw = 180.0, active_by_default = true, outfit_color = { 0.34, 0.37, 0.42 }, accessory = "laptop" },
    { id = "gu_mingchuan", name = "顾明川", pos = { 22.6, 0.0, -8.5 }, yaw = -60.0, active_by_default = true, outfit_color = { 0.14, 0.16, 0.21 }, accessory = "briefcase" },
    { id = "chen_xiaoman", name = "陈小满", pos = { 11.0, 0.0, 17.3 }, alt_pos = { 21.8, 0.0, 8.4 }, yaw = 180.0, alt_yaw = -90.0, active_by_default = false, outfit_color = { 0.78, 0.70, 0.56 }, accessory = "folder" },
    { id = "lu_zhiyuan", name = "陆志远", pos = { 0.0, 0.0, 18.2 }, yaw = 180.0, active_by_default = false, outfit_color = { 0.17, 0.19, 0.24 }, accessory = "silver_case" },
}

---@alias ColorRGB3 [number, number, number]

---@class NamedLookSpec
---@field scale ColorRGB3
---@field top ColorRGB3
---@field bottom ColorRGB3
---@field hair ColorRGB3
---@field shoes ColorRGB3

---@class CrowdTemplateSpec
---@field key string
---@field scale ColorRGB3
---@field top ColorRGB3
---@field bottom ColorRGB3
---@field hair ColorRGB3
---@field shoes ColorRGB3

-- 10 位核心 NPC 专属体型/发色/服装配色表（严格对齐 2D 透明立绘）
---@type table<string, NamedLookSpec>
local NAMED_LOOK_SPECS = {
    su_nian = {
        scale = { 0.87, 0.96, 0.87 },
        top = { 0.93, 0.89, 0.82 },
        bottom = { 0.90, 0.86, 0.79 },
        hair = { 0.09, 0.09, 0.11 },
        shoes = { 0.30, 0.20, 0.14 },
    },
    zhou_zijie = {
        scale = { 0.98, 1.01, 0.98 },
        top = { 0.36, 0.39, 0.44 },
        bottom = { 0.15, 0.20, 0.30 },
        hair = { 0.14, 0.12, 0.12 },
        shoes = { 0.78, 0.80, 0.84 },
    },
    chen_xiaoman = {
        scale = { 0.88, 0.93, 0.88 },
        top = { 0.78, 0.70, 0.56 },
        bottom = { 0.20, 0.22, 0.27 },
        hair = { 0.11, 0.10, 0.10 },
        shoes = { 0.88, 0.88, 0.90 },
    },
    lu_zhiyuan = {
        scale = { 1.08, 1.08, 1.06 },
        top = { 0.17, 0.19, 0.24 },
        bottom = { 0.14, 0.16, 0.21 },
        hair = { 0.10, 0.10, 0.12 },
        shoes = { 0.10, 0.10, 0.11 },
    },
    gu_mingchuan = {
        scale = { 1.04, 1.07, 1.03 },
        top = { 0.14, 0.16, 0.21 },
        bottom = { 0.13, 0.14, 0.18 },
        hair = { 0.34, 0.36, 0.40 },
        shoes = { 0.11, 0.10, 0.10 },
    },
    lin_mo = {
        scale = { 0.95, 0.99, 0.95 },
        top = { 0.92, 0.94, 0.97 },
        bottom = { 0.16, 0.20, 0.28 },
        hair = { 0.11, 0.11, 0.13 },
        shoes = { 0.16, 0.16, 0.18 },
    },
    lao_zhou = {
        scale = { 1.10, 0.99, 1.12 },
        top = { 0.78, 0.68, 0.44 },
        bottom = { 0.22, 0.23, 0.25 },
        hair = { 0.66, 0.68, 0.72 },
        shoes = { 0.18, 0.16, 0.14 },
    },
    mei_jie = {
        scale = { 0.92, 0.95, 0.92 },
        top = { 0.76, 0.34, 0.42 },
        bottom = { 0.16, 0.19, 0.28 },
        hair = { 0.18, 0.12, 0.10 },
        shoes = { 0.18, 0.15, 0.15 },
    },
    lao_chen = {
        scale = { 1.06, 1.03, 1.05 },
        top = { 0.15, 0.25, 0.42 },
        bottom = { 0.13, 0.20, 0.34 },
        hair = { 0.26, 0.27, 0.30 },
        shoes = { 0.12, 0.12, 0.13 },
    },
    a_qi = {
        scale = { 0.97, 1.00, 0.96 },
        top = { 0.92, 0.48, 0.18 },
        bottom = { 0.16, 0.17, 0.20 },
        hair = { 0.10, 0.10, 0.12 },
        shoes = { 0.86, 0.36, 0.20 },
    },
}

-- 10 套差异化立体路人/顾客造型模板（彻底打破克隆魔咒）
---@type CrowdTemplateSpec[]
local CROWD_TEMPLATES = {
    { key = "student_hoodie_m", scale = { 0.98, 1.00, 0.98 }, top = { 0.28, 0.56, 0.84 }, bottom = { 0.17, 0.22, 0.34 }, hair = { 0.14, 0.12, 0.11 }, shoes = { 0.86, 0.86, 0.88 } },
    { key = "student_bob_f", scale = { 0.87, 0.92, 0.87 }, top = { 0.90, 0.64, 0.68 }, bottom = { 0.24, 0.22, 0.28 }, hair = { 0.16, 0.11, 0.09 }, shoes = { 0.88, 0.85, 0.82 } },
    { key = "student_ponytail_f", scale = { 0.88, 0.95, 0.88 }, top = { 0.86, 0.78, 0.54 }, bottom = { 0.18, 0.26, 0.36 }, hair = { 0.11, 0.10, 0.11 }, shoes = { 0.90, 0.90, 0.92 } },
    { key = "geek_glasses_m", scale = { 1.00, 1.02, 0.99 }, top = { 0.36, 0.62, 0.50 }, bottom = { 0.20, 0.22, 0.25 }, hair = { 0.13, 0.12, 0.12 }, shoes = { 0.26, 0.28, 0.32 } },
    { key = "trendy_livestream_m", scale = { 0.99, 1.01, 0.98 }, top = { 0.88, 0.36, 0.48 }, bottom = { 0.15, 0.16, 0.19 }, hair = { 0.22, 0.16, 0.14 }, shoes = { 0.92, 0.92, 0.92 } },
    { key = "rider_yellow_m", scale = { 1.03, 1.01, 1.03 }, top = { 0.96, 0.76, 0.14 }, bottom = { 0.14, 0.15, 0.18 }, hair = { 0.12, 0.12, 0.14 }, shoes = { 0.16, 0.16, 0.18 } },
    { key = "rider_blue_m", scale = { 1.02, 1.00, 1.02 }, top = { 0.14, 0.58, 0.92 }, bottom = { 0.14, 0.16, 0.22 }, hair = { 0.14, 0.13, 0.13 }, shoes = { 0.16, 0.16, 0.18 } },
    { key = "office_suit_m", scale = { 1.06, 1.07, 1.04 }, top = { 0.22, 0.26, 0.34 }, bottom = { 0.17, 0.20, 0.26 }, hair = { 0.12, 0.12, 0.14 }, shoes = { 0.12, 0.12, 0.13 } },
    { key = "office_trench_f", scale = { 0.89, 0.97, 0.88 }, top = { 0.80, 0.68, 0.56 }, bottom = { 0.78, 0.66, 0.54 }, hair = { 0.12, 0.09, 0.09 }, shoes = { 0.28, 0.18, 0.14 } },
    { key = "tech_headphones_m", scale = { 1.01, 1.04, 1.00 }, top = { 0.28, 0.34, 0.42 }, bottom = { 0.16, 0.18, 0.22 }, hair = { 0.16, 0.15, 0.18 }, shoes = { 0.76, 0.82, 0.88 } },
}

-- 分年代顾客群像配比（7 个池位映射至 CROWD_TEMPLATES 索引，肉眼一眼分清年代人群）
---@type table<string, integer[]>
local ERA_CROWD_CAST = {
    era_2015 = { 1, 2, 3, 4, 9, 6, 1 },     -- 大学城卫衣背包学生党 + 零星黄骑手
    era_2018 = { 5, 6, 7, 2, 3, 9, 8 },     -- 潮牌举手机直播客 + 满街黄蓝外卖骑手 + 网红步行街白领
    era_2020 = { 2, 8, 6, 7, 9, 4, 1 },     -- 戴白色口罩 + 拎菜篮/保供袋的社区居民与保供骑手
    era_2023 = { 10, 8, 9, 4, 3, 10, 7 },   -- 戴耳机挂工牌的科技园极客与利落白领
    era_2030 = { 9, 10, 2, 8, 3, 1, 9 },    -- 轻未来风衣客与公园晨练漫步市民
}

local PATROL_PAUSE_DIST_SQ = 3.5 * 3.5
local PATROL_RESUME_DIST_SQ = 4.2 * 4.2
local PATROL_RESUME_HYSTERESIS = 1.5

---@param prop PropBuilderProp
---@return table<string, Material>
local function resolveStyleMaterials(prop)
    local mats = {}
    for _, entry in ipairs(prop.models) do
        for _, name in ipairs(entry.materials) do
            if mats[name] == nil then
                mats[name] = MaterialLibrary.Get(name)
            end
        end
    end
    return mats
end

--- 缓存并挂载程序化 3D 人物服饰/发型/饰品组合（全部打 NoStaticMerge 标签、零碰撞盒）
---@param parent Node
---@param cacheKey string
---@param buildFn fun(b: PropBuilder)
---@return Node
local function attachStyleMesh(parent, cacheKey, buildFn)
    local holder = parent:CreateChild("Style_" .. cacheKey)
    holder:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    local prop = stylePropCache_[cacheKey]
    if prop == nil then
        local b = PropBuilder.new()
        buildFn(b)
        prop = b:Build()
        stylePropCache_[cacheKey] = prop
    end
    PropBuilder.Attach(holder, prop, resolveStyleMaterials(prop))
    return holder
end

-- ==================== 可复用的高辨识度 3D 人物雕塑原语 ====================

--- 贴身布艺围裙（前片贴胸围兜 + 微弧前下摆 + 两侧腰片 + 细腰带，背部清爽露原衣裤零穿模）
---@param b PropBuilder
---@param apronCol Color
---@param trimCol Color
local function addTailoredApron(b, apronCol, trimCol)
    -- 贴胸薄围兜 + 挂颈细带
    b:Add("vcol_matte", ChamferBoxGeometry(0.24, 0.26, 0.020, 0.007):Translate(0.0, 0.99, 0.118), { color = apronCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.020, 0.14, 0.014, 0.004):Translate(-0.082, 1.17, 0.105), { color = trimCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.020, 0.14, 0.014, 0.004):Translate(0.082, 1.17, 0.105), { color = trimCol })
    -- 环腰细系带
    b:Add("vcol_matte", CylinderGeometry(0.214, 0.214, 0.028, 16):Scale(1.04, 1.0, 0.86):Translate(0.0, 0.85, 0.0), { color = trimCol })
    -- 前片微倾下摆 + 左右侧翼（贴合前身不包臀背，零短裤穿模）
    b:Add("vcol_matte", ChamferBoxGeometry(0.27, 0.34, 0.022, 0.008):ApplyQuaternion(Quaternion(-6.0, Vector3.RIGHT)):Translate(0.0, 0.69, 0.132), { color = apronCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.11, 0.33, 0.020, 0.007):ApplyQuaternion(Quaternion(0.0, -44.0, 0.0)):Translate(-0.152, 0.69, 0.095), { color = apronCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.11, 0.33, 0.020, 0.007):ApplyQuaternion(Quaternion(0.0, 44.0, 0.0)):Translate(0.152, 0.69, 0.095), { color = apronCol })
    -- 前口袋
    b:Add("vcol_matte", ChamferBoxGeometry(0.16, 0.11, 0.016, 0.005):Translate(0.0, 0.72, 0.146), { color = trimCol })
end

--- 齐肩柔顺长发（全圆润后移椭球雕塑：前脸 z>+0.06 100% 开放露眼，与同色原生前刘海无缝融合）
---@param b PropBuilder
---@param hairCol Color
---@param shoulderLen? number 垂发下沿 Y（默认 1.14）
local function addLongHair(b, hairCol, shoulderLen)
    local botY = shoulderLen or 1.14
    local hLen = math.max(0.28, 1.54 - botY)
    local midY = botY + hLen * 0.5
    -- 严格位于耳后的饱满后发冠（前缘止于 z=+0.045，100% 绝不遮挡眼睛与额头！）
    b:Add("vcol_matte", SphereGeometry(0.215, 16, 12):Scale(1.06, 0.90, 0.72):Translate(0.0, 1.54, -0.105), { color = hairCol })
    -- 后脑饱满披肩长发瀑布（圆润椭球柱 + 柔顺发尾弧度）
    b:Add("vcol_matte", CylinderGeometry(0.200, 0.236, hLen, 16):Scale(1.04, 1.0, 0.45):Translate(0.0, midY, -0.150), { color = hairCol })
    b:Add("vcol_matte", SphereGeometry(0.218, 14, 10):Scale(1.06, 0.36, 0.45):Translate(0.0, botY, -0.150), { color = hairCol })
    -- 耳后纤细披肩垂发（收于耳后 z=-0.035，柔和贴颊修颜）
    local lockH = hLen * 0.86
    local lockMid = botY + 0.04 + lockH * 0.5
    b:Add("vcol_matte", CylinderGeometry(0.044, 0.034, lockH, 10):ApplyQuaternion(Quaternion(0.0, 0.0, -4.0)):Translate(-0.188, lockMid, -0.035), { color = hairCol })
    b:Add("vcol_matte", CylinderGeometry(0.044, 0.034, lockH, 10):ApplyQuaternion(Quaternion(0.0, 0.0, 4.0)):Translate(0.188, lockMid, -0.035), { color = hairCol })
    b:Add("vcol_matte", SphereGeometry(0.036, 8, 6):Translate(-0.180, botY + 0.04, -0.035), { color = hairCol })
    b:Add("vcol_matte", SphereGeometry(0.036, 8, 6):Translate(0.180, botY + 0.04, -0.035), { color = hairCol })
end

--- 齐耳干练波波头（全有机后移椭球曲线雕塑，前脸通透、彻底消灭脑后方形木块！）
---@param b PropBuilder
---@param hairCol Color
local function addBobHair(b, hairCol)
    b:Add("vcol_matte", SphereGeometry(0.218, 16, 12):Scale(1.06, 0.90, 0.72):Translate(0.0, 1.54, -0.102), { color = hairCol })
    b:Add("vcol_matte", SphereGeometry(0.220, 16, 12):Scale(1.05, 0.78, 0.62):Translate(0.0, 1.42, -0.125), { color = hairCol })
    b:Add("vcol_matte", SphereGeometry(0.095, 12, 10):Scale(0.68, 1.32, 0.85):Translate(-0.185, 1.43, -0.045), { color = hairCol })
    b:Add("vcol_matte", SphereGeometry(0.095, 12, 10):Scale(0.68, 1.32, 0.85):Translate(0.185, 1.43, -0.045), { color = hairCol })
end

--- 脑后马尾辫 / 丸子发髻（陈小满 / 活力女生，前脸 100% 开放）
---@param b PropBuilder
---@param hairCol Color
---@param tieCol Color
local function addPonytailHair(b, hairCol, tieCol)
    b:Add("vcol_matte", SphereGeometry(0.212, 16, 12):Scale(1.04, 0.88, 0.72):Translate(0.0, 1.55, -0.100), { color = hairCol })
    -- 脑后发圈 + 低丸子发髻 + 灵动圆尾马尾垂束
    b:Add("vcol_gloss", TorusGeometry(0.062, 0.018, 8, 12):Translate(0.0, 1.52, -0.238), { color = tieCol })
    b:Add("vcol_matte", SphereGeometry(0.088, 12, 10):Translate(0.0, 1.53, -0.278), { color = hairCol })
    b:Add("vcol_matte", CylinderGeometry(0.060, 0.088, 0.28, 12):ApplyQuaternion(Quaternion(18.0, Vector3.RIGHT)):Translate(0.0, 1.35, -0.298), { color = hairCol })
    b:Add("vcol_matte", SphereGeometry(0.084, 10, 8):Scale(1.0, 0.68, 1.0):Translate(0.0, 1.22, -0.338), { color = hairCol })
end

--- 眼镜（支持细黑框 / 银边金丝框，精准贴合实测双眼中心 y=1.43, z=0.188）
---@param b PropBuilder
---@param frameMat string
---@param frameCol? Color
local function addGlasses(b, frameMat, frameCol)
    local opt = frameCol and { color = frameCol, castShadows = false } or { castShadows = false }
    b:Add(frameMat, ChamferBoxGeometry(0.088, 0.052, 0.012, 0.004):Translate(-0.066, 1.435, 0.190), opt)
    b:Add(frameMat, ChamferBoxGeometry(0.088, 0.052, 0.012, 0.004):Translate(0.066, 1.435, 0.190), opt)
    b:Add("glass_window", ChamferBoxGeometry(0.070, 0.038, 0.014, 0.003):Translate(-0.066, 1.435, 0.191), { castShadows = false })
    b:Add("glass_window", ChamferBoxGeometry(0.070, 0.038, 0.014, 0.003):Translate(0.066, 1.435, 0.191), { castShadows = false })
    b:Add(frameMat, ChamferBoxGeometry(0.044, 0.011, 0.011, 0.003):Translate(0.0, 1.440, 0.193), opt)
    b:Add(frameMat, ChamferBoxGeometry(0.011, 0.011, 0.17, 0.003):Translate(-0.118, 1.440, 0.105), opt)
    b:Add(frameMat, ChamferBoxGeometry(0.011, 0.011, 0.17, 0.003):Translate(0.118, 1.440, 0.105), opt)
end

--- 围巾（厚实针织颈圈 + 前胸贴合垂摆）
---@param b PropBuilder
---@param col Color
---@param longTails? boolean
local function addScarf(b, col, longTails)
    b:Add("vcol_matte", TorusGeometry(0.148, 0.050, 10, 16):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 1.24, 0.0), { color = col })
    if longTails ~= false then
        b:Add("vcol_matte", ChamferBoxGeometry(0.095, 0.28, 0.032, 0.012):ApplyQuaternion(Quaternion(0.0, 0.0, 5.0)):Translate(0.048, 1.07, 0.142), { color = col })
        b:Add("vcol_matte", ChamferBoxGeometry(0.082, 0.21, 0.028, 0.010):ApplyQuaternion(Quaternion(0.0, 0.0, -7.0)):Translate(-0.048, 1.10, 0.135), { color = col })
    end
end

--- 长风衣 / 羊绒大衣 / 过膝裙摆轮廓（宽松腰臀包覆零穿模，贴合薄翻领零纸板感）
---@param b PropBuilder
---@param coatCol Color
---@param hemCol Color
---@param hemY? number
local function addLongCoat(b, coatCol, hemCol, hemY)
    local botY = hemY or 0.34
    local skirtH = math.max(0.32, 0.86 - botY)
    local midY = botY + skirtH * 0.5
    b:Add("vcol_matte", ChamferBoxGeometry(0.42, 0.065, 0.22, 0.024):Translate(0.0, 1.21, -0.01), { color = coatCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.35, 0.026, 0.010):Translate(-0.115, 1.03, 0.112), { color = coatCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.35, 0.026, 0.010):Translate(0.115, 1.03, 0.112), { color = coatCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.39, 0.38, 0.045, 0.018):Translate(0.0, 1.03, -0.115), { color = coatCol })
    b:Add("vcol_matte", CylinderGeometry(0.232, 0.234, 0.046, 16):Scale(1.06, 1.0, 0.90):Translate(0.0, 0.85, 0.0), { color = hemCol })
    b:Add("vcol_matte", CylinderGeometry(0.232, 0.312, skirtH, 16):Scale(1.06, 1.0, 0.90):Translate(0.0, midY, -0.005), { color = coatCol })
    b:Add("vcol_matte", CylinderGeometry(0.278, 0.296, 0.085, 16):Scale(1.04, 1.0, 0.88):Translate(0.0, botY - 0.015, -0.005), { color = hemCol })
end

--- 背包（双肩电脑包，贴合上背不低垂）
---@param b PropBuilder
---@param bagCol Color
local function addBackpack(b, bagCol)
    b:Add("vcol_matte", ChamferBoxGeometry(0.30, 0.36, 0.14, 0.032):Translate(0.0, 1.05, -0.185), { color = bagCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.24, 0.15, 0.045, 0.016):Translate(0.0, 0.96, -0.255), { color = Color(bagCol.r * 0.82, bagCol.g * 0.82, bagCol.b * 0.82) })
    b:Add("vcol_matte", ChamferBoxGeometry(0.045, 0.32, 0.022, 0.006):Translate(-0.135, 1.07, 0.125), { color = bagCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.045, 0.32, 0.022, 0.006):Translate(0.135, 1.07, 0.125), { color = bagCol })
end

--- 渔夫帽（紧贴发冠上方，不悬浮）
---@param b PropBuilder
---@param hatCol Color
local function addBucketHat(b, hatCol)
    b:Add("vcol_matte", CylinderGeometry(0.205, 0.238, 0.13, 16):Translate(0.0, 1.71, -0.02), { color = hatCol })
    b:Add("vcol_matte", CylinderGeometry(0.242, 0.325, 0.048, 16):Translate(0.0, 1.63, -0.015), { color = hatCol })
end

--- 棒球帽 / 巡查帽（精准扣合额头上方，低帽檐不漂浮）
---@param b PropBuilder
---@param capCol Color
local function addBaseballCap(b, capCol)
    b:Add("vcol_matte", SphereGeometry(0.236, 14, 10):Scale(1.03, 0.62, 1.04):Translate(0.0, 1.66, -0.025), { color = capCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.25, 0.028, 0.18, 0.010):ApplyQuaternion(Quaternion(8.0, Vector3.RIGHT)):Translate(0.0, 1.61, 0.185), { color = capCol })
end

--- 外卖骑手头盔（带深色防风护目镜）
---@param b PropBuilder
---@param helmetCol Color
local function addRiderHelmet(b, helmetCol)
    b:Add("vcol_gloss", SphereGeometry(0.252, 14, 10):Scale(1.04, 0.84, 1.05):Translate(0.0, 1.60, -0.02), { color = helmetCol })
    b:Add("vcol_gloss", ChamferBoxGeometry(0.30, 0.10, 0.048, 0.018):Translate(0.0, 1.52, 0.218), { color = Color(0.10, 0.12, 0.16) })
end

-- ==================== 10 位核心具名 NPC 专属 3D 雕塑装配 ====================

---@param styleRoot Node
---@param npcId string
---@return table<string, Node> eraNodes
local function buildNamedNpcStyle(styleRoot, npcId)
    ---@type table<string, Node>
    local eraNodes = {}

    if npcId == "su_nian" then
        attachStyleMesh(styleRoot, "named_su_nian", function(b)
            addLongHair(b, Color(0.09, 0.09, 0.11), 1.14)
            addScarf(b, Color(0.76, 0.56, 0.36), true)
            addLongCoat(b, Color(0.93, 0.89, 0.82), Color(0.32, 0.26, 0.22), 0.34)
        end)
    elseif npcId == "zhou_zijie" then
        attachStyleMesh(styleRoot, "named_zhou_zijie", function(b)
            addGlasses(b, "vcol_matte", Color(0.10, 0.10, 0.12))
            -- 深藏青贴身开放外套 + 灰连帽卫衣兜帽与抽绳
            local navy = Color(0.14, 0.20, 0.34)
            b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.40, 0.028, 0.010):Translate(-0.125, 1.01, 0.115), { color = navy })
            b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.40, 0.028, 0.010):Translate(0.125, 1.01, 0.115), { color = navy })
            b:Add("vcol_matte", ChamferBoxGeometry(0.41, 0.42, 0.048, 0.018):Translate(0.0, 1.02, -0.115), { color = navy })
            b:Add("vcol_matte", SphereGeometry(0.135, 12, 8):Scale(1.32, 0.56, 0.86):Translate(0.0, 1.24, -0.14), { color = Color(0.42, 0.45, 0.50) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.014, 0.15, 0.014, 0.004):Translate(-0.042, 1.12, 0.128), { color = Color(0.88, 0.88, 0.90) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.014, 0.15, 0.014, 0.004):Translate(0.042, 1.12, 0.128), { color = Color(0.88, 0.88, 0.90) })
            addBackpack(b, Color(0.16, 0.18, 0.22))
        end)
    elseif npcId == "chen_xiaoman" then
        attachStyleMesh(styleRoot, "named_chen_xiaoman", function(b)
            addPonytailHair(b, Color(0.11, 0.10, 0.10), Color(0.92, 0.42, 0.36))
            -- 米卡其工装夹克 + 暗岩灰半身裙（宽松腰围零穿模）
            local khaki = Color(0.78, 0.70, 0.56)
            b:Add("vcol_matte", ChamferBoxGeometry(0.42, 0.07, 0.22, 0.022):Translate(0.0, 1.21, 0.0), { color = khaki })
            b:Add("vcol_matte", ChamferBoxGeometry(0.105, 0.095, 0.020, 0.006):Translate(-0.105, 0.94, 0.126), { color = Color(0.70, 0.62, 0.48) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.105, 0.095, 0.020, 0.006):Translate(0.105, 0.94, 0.126), { color = Color(0.70, 0.62, 0.48) })
            b:Add("vcol_matte", CylinderGeometry(0.228, 0.282, 0.40, 16):Scale(1.05, 1.0, 0.90):Translate(0.0, 0.60, 0.0), { color = Color(0.20, 0.22, 0.28) })
            -- 胸前白色工牌挂绳
            b:Add("vcol_matte", ChamferBoxGeometry(0.014, 0.18, 0.010, 0.003):Translate(0.0, 1.17, 0.130), { color = Color(0.18, 0.38, 0.74) })
            b:Add("vcol_gloss", ChamferBoxGeometry(0.080, 0.108, 0.014, 0.004):Translate(0.0, 1.04, 0.138), { color = Color(0.96, 0.97, 0.98) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.080, 0.022, 0.016, 0.002):Translate(0.0, 1.082, 0.139), { color = Color(0.20, 0.54, 0.90) })
            -- 右手持蓝色运营文件夹
            b:Add("vcol_gloss", ChamferBoxGeometry(0.20, 0.28, 0.036, 0.008):ApplyQuaternion(Quaternion(0.0, -18.0, 10.0)):Translate(0.29, 0.94, 0.16), { color = Color(0.22, 0.56, 0.90) })
        end)
    elseif npcId == "lu_zhiyuan" then
        attachStyleMesh(styleRoot, "named_lu_zhiyuan", function(b)
            -- 挺括深炭灰西装外套 + 浅灰衬衫 + 贴身西装下摆 + 深褐公文包
            local suit = Color(0.17, 0.19, 0.24)
            b:Add("vcol_matte", ChamferBoxGeometry(0.45, 0.08, 0.24, 0.022):Translate(0.0, 1.22, 0.0), { color = suit })
            b:Add("vcol_matte", ChamferBoxGeometry(0.13, 0.24, 0.022, 0.008):Translate(0.0, 1.11, 0.115), { color = Color(0.84, 0.87, 0.90) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.44, 0.028, 0.010):Translate(-0.125, 0.98, 0.118), { color = suit })
            b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.44, 0.028, 0.010):Translate(0.125, 0.98, 0.118), { color = suit })
            b:Add("vcol_matte", CylinderGeometry(0.226, 0.242, 0.30, 16):Scale(1.06, 1.0, 0.88):Translate(0.0, 0.70, -0.005), { color = suit })
            -- 右手深褐皮质公文包
            b:Add("leather", ChamferBoxGeometry(0.10, 0.28, 0.40, 0.02):Translate(0.33, 0.58, 0.05))
            b:Add("metal_brushed", ChamferBoxGeometry(0.036, 0.045, 0.11, 0.008):Translate(0.33, 0.74, 0.05))
        end)
        -- 正常年份笔挺领带 vs 2020 被裁夜松垮歪领带（由 ApplyEraVisuals 切换）
        eraNodes.lu_tie_formal = attachStyleMesh(styleRoot, "named_lu_tie_formal", function(b)
            b:Add("vcol_gloss", ChamferBoxGeometry(0.044, 0.27, 0.018, 0.005):Translate(0.0, 1.08, 0.132), { color = Color(0.48, 0.14, 0.20) })
        end)
        eraNodes.lu_tie_layoff = attachStyleMesh(styleRoot, "named_lu_tie_layoff", function(b)
            b:Add("vcol_gloss", ChamferBoxGeometry(0.044, 0.25, 0.018, 0.005):ApplyQuaternion(Quaternion(0.0, 0.0, -16.0)):Translate(0.028, 1.04, 0.136), { color = Color(0.42, 0.16, 0.22) })
        end)
        eraNodes.lu_tie_layoff:SetDeepEnabled(false)
    elseif npcId == "gu_mingchuan" then
        attachStyleMesh(styleRoot, "named_gu_mingchuan", function(b)
            -- 两鬓花白 + 银边眼镜 + 深墨长款羊绒大衣 + 灰围巾 + 公文包
            b:Add("vcol_matte", SphereGeometry(0.048, 10, 8):Scale(0.65, 1.5, 1.2):Translate(-0.205, 1.56, 0.01), { color = Color(0.76, 0.78, 0.82) })
            b:Add("vcol_matte", SphereGeometry(0.048, 10, 8):Scale(0.65, 1.5, 1.2):Translate(0.205, 1.56, 0.01), { color = Color(0.76, 0.78, 0.82) })
            addGlasses(b, "metal_steel")
            addScarf(b, Color(0.56, 0.58, 0.62), true)
            addLongCoat(b, Color(0.13, 0.15, 0.20), Color(0.22, 0.24, 0.28), 0.32)
            b:Add("leather", ChamferBoxGeometry(0.095, 0.28, 0.38, 0.02):Translate(0.33, 0.58, 0.05))
        end)
    elseif npcId == "lin_mo" then
        attachStyleMesh(styleRoot, "named_lin_mo", function(b)
            -- 微皱白衬衫翻领 + 松开深色领带 + 斜挎黑电脑包（零下肢穿模）
            b:Add("vcol_matte", ChamferBoxGeometry(0.12, 0.045, 0.028, 0.008):ApplyQuaternion(Quaternion(0.0, 0.0, 14.0)):Translate(-0.065, 1.23, 0.118), { color = Color(0.95, 0.96, 0.98) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.12, 0.045, 0.028, 0.008):ApplyQuaternion(Quaternion(0.0, 0.0, -14.0)):Translate(0.065, 1.23, 0.118), { color = Color(0.95, 0.96, 0.98) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.040, 0.25, 0.016, 0.005):ApplyQuaternion(Quaternion(0.0, 0.0, -9.0)):Translate(0.018, 1.07, 0.128), { color = Color(0.18, 0.24, 0.38) })
            -- 斜挎黑电脑包带 + 包身
            b:Add("rubber", ChamferBoxGeometry(0.036, 0.50, 0.018, 0.005):ApplyQuaternion(Quaternion(0.0, 0.0, 34.0)):Translate(-0.02, 1.00, 0.132))
            b:Add("rubber", ChamferBoxGeometry(0.13, 0.28, 0.36, 0.022):Translate(-0.29, 0.68, -0.02))
        end)
    elseif npcId == "lao_zhou" then
        attachStyleMesh(styleRoot, "named_lao_zhou", function(b)
            -- 贴身深褐帆布围裙 + 肩搭白毛巾 + 搪瓷茶缸
            addTailoredApron(b, Color(0.34, 0.22, 0.14), Color(0.24, 0.15, 0.10))
            -- 右肩搭白毛巾
            b:Add("vcol_matte", ChamferBoxGeometry(0.095, 0.24, 0.14, 0.022):Translate(0.195, 1.16, 0.03), { color = Color(0.95, 0.94, 0.90) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.098, 0.020, 0.145, 0.004):Translate(0.195, 1.08, 0.03), { color = Color(0.24, 0.48, 0.78) })
            -- 手持老搪瓷茶缸
            b:Add("vcol_gloss", CylinderGeometry(0.058, 0.058, 0.120, 12):Translate(0.31, 0.92, 0.20), { color = Color(0.94, 0.95, 0.92) })
            b:Add("vcol_matte", CylinderGeometry(0.061, 0.061, 0.016, 12):Translate(0.31, 0.975, 0.20), { color = Color(0.16, 0.34, 0.62) })
        end)
    elseif npcId == "mei_jie" then
        attachStyleMesh(styleRoot, "named_mei_jie", function(b)
            -- 圆润齐耳波波头 + 贴身深暗红格纹围裙 + 手持铁铲
            addBobHair(b, Color(0.18, 0.12, 0.10))
            local crimson = Color(0.62, 0.15, 0.22)
            local plaid = Color(0.88, 0.66, 0.56)
            addTailoredApron(b, crimson, Color(0.46, 0.10, 0.16))
            -- 格纹横竖细条（贴合胸兜与围裙前片）
            b:Add("vcol_matte", ChamferBoxGeometry(0.245, 0.015, 0.024, 0.003):Translate(0.0, 0.99, 0.120), { color = plaid })
            b:Add("vcol_matte", ChamferBoxGeometry(0.015, 0.26, 0.024, 0.003):Translate(-0.058, 0.99, 0.120), { color = plaid })
            b:Add("vcol_matte", ChamferBoxGeometry(0.015, 0.26, 0.024, 0.003):Translate(0.058, 0.99, 0.120), { color = plaid })
            b:Add("vcol_matte", ChamferBoxGeometry(0.275, 0.016, 0.026, 0.003):ApplyQuaternion(Quaternion(-6.0, Vector3.RIGHT)):Translate(0.0, 0.72, 0.134), { color = plaid })
            b:Add("vcol_matte", ChamferBoxGeometry(0.275, 0.016, 0.026, 0.003):ApplyQuaternion(Quaternion(-6.0, Vector3.RIGHT)):Translate(0.0, 0.59, 0.148), { color = plaid })
            b:Add("vcol_matte", ChamferBoxGeometry(0.016, 0.34, 0.026, 0.003):ApplyQuaternion(Quaternion(-6.0, Vector3.RIGHT)):Translate(-0.072, 0.69, 0.134), { color = plaid })
            b:Add("vcol_matte", ChamferBoxGeometry(0.016, 0.34, 0.026, 0.003):ApplyQuaternion(Quaternion(-6.0, Vector3.RIGHT)):Translate(0.072, 0.69, 0.134), { color = plaid })
            b:Add("metal_steel", ChamferBoxGeometry(0.10, 0.016, 0.32, 0.005):Translate(0.30, 0.94, 0.23))
        end)
    elseif npcId == "lao_chen" then
        attachStyleMesh(styleRoot, "named_lao_chen", function(b)
            -- 深藏青立领制服夹克 + 贴合巡查帽 + 腋下巡查记录板
            local navy = Color(0.14, 0.24, 0.42)
            addBaseballCap(b, navy)
            b:Add("vcol_matte", CylinderGeometry(0.128, 0.146, 0.082, 12):Translate(0.0, 1.25, 0.0), { color = navy })
            b:Add("vcol_matte", ChamferBoxGeometry(0.095, 0.028, 0.075, 0.006):Translate(-0.185, 1.23, 0.0), { color = Color(0.76, 0.80, 0.88) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.095, 0.028, 0.075, 0.006):Translate(0.185, 1.23, 0.0), { color = Color(0.76, 0.80, 0.88) })
            b:Add("metal_brushed", ChamferBoxGeometry(0.055, 0.036, 0.016, 0.004):Translate(0.095, 1.12, 0.128))
            b:Add("rubber", CylinderGeometry(0.214, 0.214, 0.044, 16):Scale(1.05, 1.0, 0.86):Translate(0.0, 0.84, 0.0))
            b:Add("metal_steel", ChamferBoxGeometry(0.058, 0.048, 0.022, 0.005):Translate(0.0, 0.84, 0.175))
            -- 腋下夹着深色巡查记录板
            b:Add("vcol_matte", ChamferBoxGeometry(0.040, 0.30, 0.22, 0.008):Translate(0.27, 0.94, 0.06), { color = Color(0.18, 0.20, 0.24) })
            b:Add("vcol_gloss", ChamferBoxGeometry(0.044, 0.22, 0.17, 0.004):Translate(0.275, 0.93, 0.06), { color = Color(0.95, 0.95, 0.92) })
        end)
    elseif npcId == "a_qi" then
        attachStyleMesh(styleRoot, "named_a_qi", function(b)
            -- 贴合黑色渔夫帽 + 多口袋黑色工装马甲 + 胸前挂黑色微单相机与镜头筒
            local black = Color(0.11, 0.12, 0.14)
            addBucketHat(b, black)
            b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.39, 0.028, 0.010):Translate(-0.12, 1.02, 0.115), { color = black })
            b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.39, 0.028, 0.010):Translate(0.12, 1.02, 0.115), { color = black })
            b:Add("vcol_matte", ChamferBoxGeometry(0.40, 0.40, 0.045, 0.016):Translate(0.0, 1.02, -0.115), { color = black })
            b:Add("vcol_matte", ChamferBoxGeometry(0.095, 0.095, 0.025, 0.006):Translate(-0.12, 0.92, 0.135), { color = Color(0.18, 0.19, 0.22) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.095, 0.095, 0.025, 0.006):Translate(0.12, 0.92, 0.135), { color = Color(0.18, 0.19, 0.22) })
            -- 胸前挂黑色微单相机 + 镜头筒
            b:Add("rubber", ChamferBoxGeometry(0.016, 0.20, 0.012, 0.003):Translate(-0.065, 1.17, 0.136))
            b:Add("rubber", ChamferBoxGeometry(0.016, 0.20, 0.012, 0.003):Translate(0.065, 1.17, 0.136))
            b:Add("vcol_matte", ChamferBoxGeometry(0.14, 0.095, 0.065, 0.012):Translate(0.0, 1.04, 0.162), { color = Color(0.10, 0.11, 0.13) })
            b:Add("vcol_gloss", CylinderGeometry(0.038, 0.042, 0.085, 12):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 1.035, 0.222), { color = Color(0.08, 0.09, 0.11) })
            b:Add("metal_steel", CylinderGeometry(0.043, 0.043, 0.014, 12):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 1.035, 0.250))
        end)
    end

    -- 2020 时期室外佩戴白色口罩叠加节点（老陈/林默/阿柒/陈小满在 2020-2022 自动佩戴）
    if npcId == "lao_chen" or npcId == "lin_mo" or npcId == "a_qi" or npcId == "chen_xiaoman" then
        eraNodes.era_mask_2020 = attachStyleMesh(styleRoot, "common_mask_2020", function(b)
            b:Add("vcol_matte", ChamferBoxGeometry(0.185, 0.088, 0.028, 0.012):Translate(0.0, 1.355, 0.185), { color = Color(0.95, 0.97, 0.99) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.010, 0.010, 0.15, 0.003):Translate(-0.105, 1.365, 0.108), { color = Color(0.86, 0.88, 0.92) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.010, 0.010, 0.15, 0.003):Translate(0.105, 1.365, 0.108), { color = Color(0.86, 0.88, 0.92) })
        end)
        eraNodes.era_mask_2020:SetDeepEnabled(false)
    end

    return eraNodes
end

--- 为单个顾客池槽位预挂载其立体造型模板（可按年代 O(1) 切换显隐）
---@param styleRoot Node
---@param tplKey string
---@return Node
local function buildCrowdTemplateNode(styleRoot, tplKey)
    return attachStyleMesh(styleRoot, "crowd_" .. tplKey, function(b)
        if tplKey == "student_hoodie_m" then
            addBaseballCap(b, Color(0.18, 0.28, 0.48))
            addBackpack(b, Color(0.22, 0.26, 0.34))
        elseif tplKey == "student_bob_f" then
            addBobHair(b, Color(0.16, 0.11, 0.09))
            b:Add("vcol_matte", CylinderGeometry(0.226, 0.285, 0.40, 16):Scale(1.05, 1.0, 0.90):Translate(0.0, 0.60, 0.0), { color = Color(0.24, 0.22, 0.28) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.085, 0.24, 0.26, 0.02):Translate(-0.29, 0.72, 0.02), { color = Color(0.92, 0.86, 0.76) })
        elseif tplKey == "student_ponytail_f" then
            addPonytailHair(b, Color(0.11, 0.10, 0.11), Color(0.94, 0.66, 0.28))
            b:Add("vcol_matte", CylinderGeometry(0.226, 0.280, 0.38, 16):Scale(1.05, 1.0, 0.90):Translate(0.0, 0.60, 0.0), { color = Color(0.18, 0.26, 0.36) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.075, 0.17, 0.21, 0.018):Translate(0.28, 0.76, 0.02), { color = Color(0.82, 0.44, 0.38) })
        elseif tplKey == "geek_glasses_m" then
            addGlasses(b, "vcol_matte", Color(0.12, 0.12, 0.14))
            addBackpack(b, Color(0.16, 0.20, 0.24))
        elseif tplKey == "trendy_livestream_m" then
            addBucketHat(b, Color(0.14, 0.14, 0.18))
            -- 举手机直播支架
            b:Add("metal_steel", CylinderGeometry(0.015, 0.015, 0.44, 8):Translate(0.31, 1.18, 0.32))
            b:Add("emissive_screen_blue", ChamferBoxGeometry(0.088, 0.145, 0.018, 0.005):Translate(0.31, 1.43, 0.33), { castShadows = false })
        elseif tplKey == "rider_yellow_m" then
            addRiderHelmet(b, Color(0.96, 0.76, 0.14))
            b:Add("vcol_matte", ChamferBoxGeometry(0.24, 0.11, 0.065, 0.014):Translate(0.0, 0.86, 0.155), { color = Color(0.12, 0.12, 0.14) })
        elseif tplKey == "rider_blue_m" then
            addRiderHelmet(b, Color(0.14, 0.58, 0.92))
            b:Add("vcol_matte", ChamferBoxGeometry(0.24, 0.11, 0.065, 0.014):Translate(0.0, 0.86, 0.155), { color = Color(0.92, 0.94, 0.98) })
        elseif tplKey == "office_suit_m" then
            b:Add("vcol_matte", ChamferBoxGeometry(0.13, 0.22, 0.022, 0.008):Translate(0.0, 1.11, 0.116), { color = Color(0.92, 0.94, 0.96) })
            b:Add("vcol_gloss", ChamferBoxGeometry(0.040, 0.23, 0.016, 0.005):Translate(0.0, 1.06, 0.130), { color = Color(0.18, 0.32, 0.58) })
            b:Add("leather", ChamferBoxGeometry(0.095, 0.26, 0.36, 0.02):Translate(0.32, 0.58, 0.04))
        elseif tplKey == "office_trench_f" then
            addLongHair(b, Color(0.12, 0.09, 0.09), 1.16)
            addLongCoat(b, Color(0.80, 0.68, 0.56), Color(0.30, 0.24, 0.20), 0.38)
            b:Add("leather", ChamferBoxGeometry(0.085, 0.21, 0.25, 0.02):Translate(-0.30, 0.70, 0.03))
        else -- tech_headphones_m
            -- 2023+ 极客头戴式降噪耳机 + 胸前工牌
            b:Add("metal_steel", TorusGeometry(0.228, 0.020, 8, 16, math.pi):Translate(0.0, 1.54, -0.01))
            b:Add("vcol_gloss", CylinderGeometry(0.064, 0.064, 0.052, 12):ApplyQuaternion(Quaternion(90.0, Vector3.FORWARD)):Translate(-0.235, 1.48, -0.01), { color = Color(0.16, 0.18, 0.22) })
            b:Add("vcol_gloss", CylinderGeometry(0.064, 0.064, 0.052, 12):ApplyQuaternion(Quaternion(90.0, Vector3.FORWARD)):Translate(0.235, 1.48, -0.01), { color = Color(0.16, 0.18, 0.22) })
            b:Add("vcol_gloss", ChamferBoxGeometry(0.078, 0.105, 0.014, 0.004):Translate(0.0, 1.04, 0.134), { color = Color(0.92, 0.96, 0.98) })
        end
    end)
end

---@param node Node|nil
---@param out AnimatedModel[]
local function collectAnimatedModels(node, out)
    if node == nil then
        return
    end
    local am = node:GetComponent("AnimatedModel", false) --[[@as AnimatedModel|nil]]
    if am ~= nil then
        table.insert(out, am)
    end
    local count = node:GetNumChildren(false)
    for i = 0, count - 1 do
        local child = node:GetChild(i)
        if child ~= nil then
            collectAnimatedModels(child, out)
        end
    end
end

--- 扫描并缓存角色头发与鞋履材质槽位（支持发色与鞋履差异化重绘，0 运行时递归开销）
---@param modelNode Node
---@param outfitTarget CharacterOutfitTarget
---@return CharacterSlotHandles
local function collectCharacterSlotHandles(modelNode, outfitTarget)
    ---@type { model: AnimatedModel, index: integer }[]
    local hairSlots = {}
    ---@type { model: AnimatedModel, index: integer }[]
    local shoeSlots = {}
    ---@type AnimatedModel[]
    local models = {}
    collectAnimatedModels(modelNode, models)
    for _, am in ipairs(models) do
        local numGeoms = 0
        local okNum, rawNum = pcall(function() return am:GetNumGeometries() end)
        if okNum and type(rawNum) == "number" then
            numGeoms = math.floor(rawNum)
        end
        for idx = 0, numGeoms - 1 do
            local matName = ""
            pcall(function()
                local curMat = am:GetMaterial(idx)
                if curMat ~= nil then
                    matName = string.lower(tostring(curMat:GetName() or ""))
                end
            end)
            if string.find(matName, "hair", 1, true) ~= nil
                or string.find(matName, "dtbkkdskblvrseorzzugb2rt", 1, true) ~= nil
                or string.find(matName, "hbd52dlrsmyzdbo4bfvfqqbv", 1, true) ~= nil then
                table.insert(hairSlots, { model = am, index = idx })
            elseif string.find(matName, "shoe", 1, true) ~= nil
                or string.find(matName, "dqcdocetwuqvenmxug7gzpl3", 1, true) ~= nil
                or string.find(matName, "gqhbqufcbcb_wxjak0v1hvzu", 1, true) ~= nil then
                table.insert(shoeSlots, { model = am, index = idx })
            end
        end
    end
    return {
        outfitTarget = outfitTarget,
        hairSlots = hairSlots,
        shoeSlots = shoeSlots,
    }
end

---@param handles CharacterSlotHandles|nil
---@param topMat Material|nil
---@param bottomMat Material|nil
---@param hairMat Material|nil
---@param shoeMat Material|nil
local function applySlotMaterials(handles, topMat, bottomMat, hairMat, shoeMat)
    if handles == nil then
        return
    end
    MaterialLibrary.SetCachedOutfit(handles.outfitTarget, topMat, bottomMat)
    if hairMat ~= nil then
        for _, slot in ipairs(handles.hairSlots) do
            pcall(function() slot.model:SetMaterial(slot.index, hairMat) end)
        end
    end
    if shoeMat ~= nil then
        for _, slot in ipairs(handles.shoeSlots) do
            pcall(function() slot.model:SetMaterial(slot.index, shoeMat) end)
        end
    end
end

--- 同步命名 NPC 的年代子挂件显隐（杜绝 SetDeepEnabled(true) 递归复活隐藏变体）
---@param agent NamedNpcAgent
---@param eraYear integer
local function syncNamedEraSubNodes(agent, eraYear)
    local is2020 = (eraYear >= 2020 and eraYear <= 2022)
    if agent.eraNodes.lu_tie_formal ~= nil then
        agent.eraNodes.lu_tie_formal:SetDeepEnabled(not is2020)
    end
    if agent.eraNodes.lu_tie_layoff ~= nil then
        agent.eraNodes.lu_tie_layoff:SetDeepEnabled(is2020)
    end
    if agent.eraNodes.era_mask_2020 ~= nil then
        agent.eraNodes.era_mask_2020:SetDeepEnabled(is2020)
    end
    if agent.eraNodes.era_umbrella_2020 ~= nil then
        agent.eraNodes.era_umbrella_2020:SetDeepEnabled(is2020)
    end
    -- 苏念在 2020 雨夜同样撑起透明雨伞（与 MQ_06 雨夜救场共用同一挂件，绝不叠两把伞！）
    if agent.id == "su_nian" and agent.accessoryNode ~= nil then
        agent.accessoryNode:SetDeepEnabled((agent.accessoryEnabled == true) or is2020)
    end
end

--- 统一同步命名 NPC 节点与其挂件显隐，杜绝 SetDeepEnabled(true) 递归复活隐藏挂件（如晴夜苏念雨伞或非 2020 口罩）
---@param agent NamedNpcAgent
---@param show boolean
---@param eraYear? integer
local function applyNpcVisibility(agent, show, eraYear)
    local vis = (show == true)
    agent.visible = vis
    agent.node:SetDeepEnabled(vis)
    if vis then
        if agent.accessoryNode ~= nil then
            agent.accessoryNode:SetDeepEnabled(agent.accessoryEnabled == true)
        end
        syncNamedEraSubNodes(agent, eraYear or 2015)
    end
end

--- 同步单个顾客池节点的当前启用造型与 2020 口罩/保供菜袋显隐
---@param c CustomerPoolAgent
---@param eraYear integer
local function syncCustomerVisualNodes(c, eraYear)
    local is2020 = (eraYear >= 2020 and eraYear <= 2022)
    for k, node in pairs(c.styleNodes) do
        node:SetDeepEnabled(k == c.activeStyleKey)
    end
    local showMask = is2020 and (c.activeStyleKey ~= "rider_yellow_m" and c.activeStyleKey ~= "rider_blue_m")
    if c.eraMaskNode ~= nil then
        c.eraMaskNode:SetDeepEnabled(showMask)
    end
    if c.eraBagNode ~= nil then
        c.eraBagNode:SetDeepEnabled(is2020 and c.vipId == nil)
    end
end

--- 构建单个轻量人形角色节点（带 FSM + 上下装/发色/鞋履精准着色 + 缓存槽位句柄，零 KawaiiPhysics）
---@param parent Node
---@param nodeName string
---@param r number
---@param g number
---@param b number
---@param bottomMat? Material
---@param hairMat? Material
---@param shoeMat? Material
---@param bodyScale? Vector3
---@return Node root, Node modelNode, Vector3 baseScale, AnimationStateMachine|nil fsm, CharacterSlotHandles slotHandles
local function buildHumanoidNode(parent, nodeName, r, g, b, bottomMat, hairMat, shoeMat, bodyScale)
    local root = parent:CreateChild(nodeName)
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)

    local modelNode = root:CreateChild("ModelNode")
    local loaded = false
    local prefabFile = cache:GetResource("XMLFile", GameConfig.PLAYER.Prefab)
    if prefabFile ~= nil then
        loaded = modelNode:LoadXML(prefabFile:GetRoot())
    end
    if not loaded then
        local adjustNode = modelNode:CreateChild("AdjustNode")
        adjustNode.rotation = Quaternion(180.0, Vector3(0.0, 1.0, 0.0))
        local am = adjustNode:CreateComponent("AnimatedModel") --[[@as AnimatedModel]]
        local mdl = cache:GetResource("Model", GameConfig.PLAYER.FallbackModel)
        if mdl ~= nil then
            am.model = mdl
        end
        am.castShadows = true
    end

    local rawBase = modelNode.scale
    local baseScale = Vector3(rawBase.x, rawBase.y, rawBase.z)
    if bodyScale ~= nil then
        modelNode.scale = Vector3(baseScale.x * bodyScale.x, baseScale.y * bodyScale.y, baseScale.z * bodyScale.z)
    end

    local topMat = MaterialLibrary.GetOutfitMaterial(r, g, b)
    local resolvedBottom = bottomMat or MaterialLibrary.GetBottomOutfitMaterial(r, g, b)
    local outfitTarget = MaterialLibrary.ApplyCharacterOutfit(modelNode, topMat, resolvedBottom)
    local slotHandles = collectCharacterSlotHandles(modelNode, outfitTarget)
    applySlotMaterials(slotHandles, topMat, resolvedBottom, hairMat, shoeMat)

    ---@type AnimationStateMachine|nil
    local fsm = nil
    local normalFSM = cache:GetResource("JSONFile", GameConfig.PLAYER.NormalFSM)
    if normalFSM ~= nil then
        local fsmComp = modelNode:CreateComponent("AnimationStateMachine") --[[@as AnimationStateMachine]]
        fsmComp:LoadFromJSONFile(normalFSM)
        fsmComp:Start()
        fsmComp:SetBool("isGrounded", true)
        fsmComp:SetFloat("moveSpeed", 0.0)
        fsm = fsmComp
    end

    return root, modelNode, baseScale, fsm, slotHandles
end

---@param raw any
---@param defR number
---@param defG number
---@param defB number
---@return number, number, number
local function parseColorRGB(raw, defR, defG, defB)
    if type(raw) == "table" then
        local r = tonumber(raw.r or raw[1]) or defR
        local g = tonumber(raw.g or raw[2]) or defG
        local b = tonumber(raw.b or raw[3]) or defB
        if r > 1.0 or g > 1.0 or b > 1.0 then
            r, g, b = r / 255.0, g / 255.0, b / 255.0
        end
        return r, g, b
    end
    return defR, defG, defB
end

---@param year integer
---@return string
local function resolveEraCastKey(year)
    if year <= 2017 then return "era_2015" end
    if year <= 2019 then return "era_2018" end
    if year <= 2022 then return "era_2020" end
    if year <= 2029 then return "era_2023" end
    return "era_2030"
end

--- 创建 NPC 与顾客池管理器
---@param scene Scene
---@param npcsData? table
---@param layoutData? table
---@return NpcAgentManagerInstance
function NpcAgentManager.Create(scene, npcsData, layoutData)
    local self = setmetatable({}, NpcAgentManagerInstance)
    self.scene_ = scene
    self.root_ = scene:CreateChild("NpcAndCrowd")
    self.root_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    self.namedNpcs_ = {}
    self.namedOrder_ = {}
    self.customers_ = {}
    self.queueOccupancy_ = {}
    self.queueSlots_ = {}
    self.helperActive_ = false
    self.nextCustomerId_ = 1
    self.cullTimer_ = 0.0
    self.activeSkeletonCount_ = 1
    self.eraYear_ = 2015
    self.elapsed_ = 0.0
    self.lastExpiredCount_ = 0
    self.lastExpiredOrders_ = {}
    self.lastExpiredLinMo_ = false
    self.chenHired_ = false

    self.linMoTopMat_ = MaterialLibrary.GetOutfitMaterial(0.92, 0.94, 0.97)
    self.linMoBottomMat_ = MaterialLibrary.GetOutfitMaterial(0.16, 0.20, 0.28)
    self.linMoHairMat_ = MaterialLibrary.GetOutfitMaterial(0.11, 0.11, 0.13)
    self.linMoShoeMat_ = MaterialLibrary.GetOutfitMaterial(0.16, 0.16, 0.18)

    self.luSuitTopMat_ = MaterialLibrary.GetOutfitMaterial(0.17, 0.19, 0.24)
    self.luSuitBottomMat_ = MaterialLibrary.GetOutfitMaterial(0.14, 0.16, 0.21)
    self.luHairMat_ = MaterialLibrary.GetOutfitMaterial(0.10, 0.10, 0.12)
    self.luShoeMat_ = MaterialLibrary.GetOutfitMaterial(0.10, 0.10, 0.11)

    -- 解析队列槽位（最多 5 位排队）
    local rawSlots = (layoutData and type(layoutData.QUEUE_SLOTS) == "table" and #layoutData.QUEUE_SLOTS > 0)
        and layoutData.QUEUE_SLOTS
        or GameConfig.DEFAULT_QUEUE_SLOTS
    for i, sp in ipairs(rawSlots) do
        self.queueSlots_[i] = GameConfig.ToVector3(sp)
        self.queueOccupancy_[i] = nil
    end

    -- 兼职学弟安全站位（位于 Lv2 副铁板东侧操作区，绝不穿立柱或扩展台）
    local rawHelperPos = (layoutData and type(layoutData.POINTS) == "table" and layoutData.POINTS.stall_helper_work_pos ~= nil)
        and GameConfig.ToVector3(layoutData.POINTS.stall_helper_work_pos)
        or GameConfig.ToVector3(GameConfig.DEFAULT_POINTS.stall_helper_work_pos)
    if rawHelperPos.x < -18.35 then
        rawHelperPos = Vector3(-18.15, 0.0, 4.55)
    end
    self.helperPos_ = rawHelperPos

    -- 1. 创建 10 位审定核心具名 NPC（差异化体型/发色/3D 发型服饰/手持物，1:1 呼应 2D 立绘）
    local byIdSource = {}
    if npcsData and type(npcsData.npcs) == "table" then
        for _, item in ipairs(npcsData.npcs) do
            if type(item) == "table" and item.id then
                byIdSource[item.id] = item
            end
        end
    end

    for idx, fb in ipairs(FALLBACK_NPCS) do
        local src = byIdSource[fb.id] or {}
        local pos = GameConfig.ToVector3(src.pos or fb.pos)
        local yaw = tonumber(src.yaw) or fb.yaw
        local look = NAMED_LOOK_SPECS[fb.id]
        local r, g, b = 0.5, 0.6, 0.8
        local bottomMat
        local hairMat
        local shoeMat
        local bodyScale = Vector3(1.0, 1.0, 1.0)

        if look ~= nil then
            r, g, b = look.top[1], look.top[2], look.top[3]
            bottomMat = MaterialLibrary.GetOutfitMaterial(look.bottom[1], look.bottom[2], look.bottom[3])
            hairMat = MaterialLibrary.GetOutfitMaterial(look.hair[1], look.hair[2], look.hair[3])
            shoeMat = MaterialLibrary.GetOutfitMaterial(look.shoes[1], look.shoes[2], look.shoes[3])
            bodyScale = Vector3(look.scale[1], look.scale[2], look.scale[3])
        else
            local pr, pg, pb = parseColorRGB(src.outfit_color or fb.outfit_color, 0.5, 0.6, 0.8)
            r, g, b = pr, pg, pb
            bottomMat = MaterialLibrary.GetBottomOutfitMaterial(pr, pg, pb)
            hairMat = MaterialLibrary.GetOutfitMaterial(0.14, 0.12, 0.11)
            shoeMat = MaterialLibrary.GetOutfitMaterial(0.16, 0.16, 0.18)
        end

        local activeDef = false
        if src.active_by_default ~= nil then
            if src.active_by_default == true then
                activeDef = true
            end
        elseif fb.active_by_default == true then
            activeDef = true
        end

        local node, modelNode, baseScale, fsm, slotHandles = buildHumanoidNode(
            self.root_,
            "NPC_" .. fb.id,
            r,
            g,
            b,
            bottomMat,
            hairMat,
            shoeMat,
            bodyScale
        )
        node.position = pos
        node.rotation = Quaternion(0.0, yaw, 0.0)
        node:SetVar(StringHash(GameConfig.INTERACT_VAR), Variant("npc:" .. fb.id))
        node:SetVar(StringHash(GameConfig.INTERACT_KIND_VAR), Variant("npc"))

        -- 挂载专属 3D 造型层（同比例缩放 + 随待机呼吸律动）
        local styleRoot = node:CreateChild("NpcStyleRoot")
        styleRoot:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        styleRoot.scale = Vector3(bodyScale.x, bodyScale.y, bodyScale.z)
        local eraNodes = buildNamedNpcStyle(styleRoot, fb.id)

        -- 仅对苏念保留可开关透明雨伞挂件；2020 细雨户外核心角色（陆志远/老周）复用同款透明雨伞（零新增资源）
        ---@type Node|nil
        local accNode = nil
        local accEnabled = false
        if fb.id == "su_nian" then
            accNode = PropFactory.CreateNpcAccessory(node, "umbrella")
            if accNode ~= nil then
                accNode:SetDeepEnabled(false)
            end
        elseif fb.id == "lu_zhiyuan" or fb.id == "lao_zhou" then
            local umb2020 = PropFactory.CreateNpcAccessory(node, "umbrella")
            if umb2020 ~= nil then
                umb2020:SetDeepEnabled(false)
                eraNodes.era_umbrella_2020 = umb2020
            end
        end

        local rawAltPos = src.alt_pos or fb.alt_pos
        local altPos = rawAltPos ~= nil and GameConfig.ToVector3(rawAltPos) or nil
        local altYaw = tonumber(src.alt_yaw or fb.alt_yaw)

        local patrolPts = nil
        local patrolWaits = nil
        local rawPatrol = src.patrol_points or fb.patrol_points
        if type(rawPatrol) == "table" and #rawPatrol >= 2 then
            patrolPts = {}
            patrolWaits = {}
            for _, pt in ipairs(rawPatrol) do
                table.insert(patrolPts, GameConfig.ToVector3(pt))
                local waitSec = (type(pt) == "table" and tonumber(pt.wait)) or 5.0
                table.insert(patrolWaits, waitSec)
            end
        end
        local patrolSpeed = tonumber(src.patrol_speed or fb.patrol_speed) or 1.4
        local autoPatrol = (patrolPts ~= nil) and (patrolSpeed > 0.01) and (fb.id == "lao_chen" or fb.id == "a_qi")

        ---@type NamedNpcAgent
        local agent = {
            id = fb.id,
            name = tostring(src.name or fb.name),
            node = node,
            modelNode = modelNode,
            baseModelScale = baseScale,
            bodyScale = bodyScale,
            styleRoot = styleRoot,
            stylePhase = idx * 0.73,
            slotHandles = slotHandles,
            eraNodes = eraNodes,
            fsm = fsm,
            accessoryNode = accNode,
            accessoryEnabled = accEnabled,
            homePos = Vector3(pos.x, pos.y, pos.z),
            homeYaw = yaw,
            altPos = altPos,
            altYaw = altYaw,
            currentPos = Vector3(pos.x, pos.y, pos.z),
            yaw = yaw,
            patrolPoints = patrolPts,
            patrolWaits = patrolWaits,
            patrolEnabled = autoPatrol,
            patrolIndex = 2,
            patrolWait = 0.0,
            patrolSpeed = patrolSpeed,
            patrolPausedForPlayer = false,
            patrolResumeTimer = 0.0,
            chapterEnabled = activeDef,
            visible = activeDef,
            priority = activeDef and 10 or 5,
        }
        applyNpcVisibility(agent, activeDef, self.eraYear_)
        self.namedNpcs_[fb.id] = agent
        table.insert(self.namedOrder_, fb.id)
    end

    -- 2. 创建兼职 3D 学弟帮工（暖黄卫衣 + 棒球帽 + 围裙 + 深蓝牛仔长裤，默认隐藏，MQ_07 雇佣后现身）
    local hScale = Vector3(0.96, 0.98, 0.96)
    local hNode, _, _, hFsm = buildHumanoidNode(
        self.root_,
        "StallHelper_01",
        0.96,
        0.78,
        0.22,
        MaterialLibrary.GetOutfitMaterial(0.18, 0.24, 0.36),
        MaterialLibrary.GetOutfitMaterial(0.14, 0.12, 0.11),
        MaterialLibrary.GetOutfitMaterial(0.86, 0.86, 0.88),
        hScale
    )
    hNode.position = self.helperPos_
    hNode.rotation = Quaternion(0.0, -90.0, 0.0)
    local hStyleRoot = hNode:CreateChild("HelperStyleRoot")
    hStyleRoot:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    hStyleRoot.scale = hScale
    attachStyleMesh(hStyleRoot, "helper_student_apron", function(b)
        addBaseballCap(b, Color(0.88, 0.42, 0.16))
        addTailoredApron(b, Color(0.94, 0.72, 0.18), Color(0.76, 0.50, 0.12))
    end)
    hNode:SetDeepEnabled(false)
    self.helperNode_ = hNode
    self.helperFsm_ = hFsm

    -- 3. 预分配 7 个差异化 3D 顾客对象池（+1 帮工 = 池上限 8，严守全场景 <=15 骨骼）
    local poolCount = math.max(1, GameConfig.BUDGET.MaxCustomerPool - 1)
    local defaultCast = ERA_CROWD_CAST.era_2015
    for i = 1, poolCount do
        local tplIdx = defaultCast[((i - 1) % #defaultCast) + 1] or 1
        local tpl = CROWD_TEMPLATES[tplIdx] or CROWD_TEMPLATES[1]
        ---@cast tpl CrowdTemplateSpec
        local cTopMat = MaterialLibrary.GetOutfitMaterial(tpl.top[1], tpl.top[2], tpl.top[3])
        local cBottomMat = MaterialLibrary.GetOutfitMaterial(tpl.bottom[1], tpl.bottom[2], tpl.bottom[3])
        local cHairMat = MaterialLibrary.GetOutfitMaterial(tpl.hair[1], tpl.hair[2], tpl.hair[3])
        local cShoeMat = MaterialLibrary.GetOutfitMaterial(tpl.shoes[1], tpl.shoes[2], tpl.shoes[3])
        local cScale = Vector3(tpl.scale[1], tpl.scale[2], tpl.scale[3])

        local cNode, cModelNode, cBaseScale, cFsm, cSlotHandles = buildHumanoidNode(
            self.root_,
            "CustomerPool_" .. tostring(i),
            tpl.top[1],
            tpl.top[2],
            tpl.top[3],
            cBottomMat,
            cHairMat,
            cShoeMat,
            cScale
        )
        cNode.position = Vector3(-6.5, 0.0, -6.5)

        local cStyleRoot = cNode:CreateChild("CrowdStyleRoot")
        cStyleRoot:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        cStyleRoot.scale = cScale

        -- 预挂当前模板、各年代特色模板与林默/陆志远 VIP 造型节点（O(1) 切换显隐，零重复建网格）
        ---@type table<string, Node>
        local styleNodes = {}
        for tIdx = 1, #CROWD_TEMPLATES do
            local tKey = CROWD_TEMPLATES[tIdx].key
            local sn = buildCrowdTemplateNode(cStyleRoot, tKey)
            sn:SetDeepEnabled(tKey == tpl.key)
            styleNodes[tKey] = sn
        end
        styleNodes.vip_lin_mo = attachStyleMesh(cStyleRoot, "named_lin_mo", function(b)
            b:Add("vcol_matte", ChamferBoxGeometry(0.12, 0.045, 0.028, 0.008):ApplyQuaternion(Quaternion(0.0, 0.0, 14.0)):Translate(-0.065, 1.23, 0.118), { color = Color(0.95, 0.96, 0.98) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.12, 0.045, 0.028, 0.008):ApplyQuaternion(Quaternion(0.0, 0.0, -14.0)):Translate(0.065, 1.23, 0.118), { color = Color(0.95, 0.96, 0.98) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.040, 0.25, 0.016, 0.005):ApplyQuaternion(Quaternion(0.0, 0.0, -9.0)):Translate(0.018, 1.07, 0.128), { color = Color(0.18, 0.24, 0.38) })
            b:Add("rubber", ChamferBoxGeometry(0.036, 0.50, 0.018, 0.005):ApplyQuaternion(Quaternion(0.0, 0.0, 34.0)):Translate(-0.02, 1.00, 0.132))
            b:Add("rubber", ChamferBoxGeometry(0.13, 0.28, 0.36, 0.022):Translate(-0.29, 0.68, -0.02))
        end)
        styleNodes.vip_lin_mo:SetDeepEnabled(false)

        styleNodes.vip_lu_zhiyuan = attachStyleMesh(cStyleRoot, "vip_lu_2020", function(b)
            local suit = Color(0.17, 0.19, 0.24)
            b:Add("vcol_matte", ChamferBoxGeometry(0.45, 0.08, 0.24, 0.022):Translate(0.0, 1.22, 0.0), { color = suit })
            b:Add("vcol_matte", ChamferBoxGeometry(0.13, 0.24, 0.022, 0.008):Translate(0.0, 1.11, 0.115), { color = Color(0.84, 0.87, 0.90) })
            b:Add("vcol_gloss", ChamferBoxGeometry(0.044, 0.25, 0.018, 0.005):ApplyQuaternion(Quaternion(0.0, 0.0, -16.0)):Translate(0.028, 1.04, 0.136), { color = Color(0.42, 0.16, 0.22) })
            b:Add("vcol_matte", CylinderGeometry(0.226, 0.242, 0.30, 16):Scale(1.06, 1.0, 0.88):Translate(0.0, 0.70, -0.005), { color = suit })
            b:Add("leather", ChamferBoxGeometry(0.10, 0.28, 0.40, 0.02):Translate(0.33, 0.58, 0.05))
        end)
        styleNodes.vip_lu_zhiyuan:SetDeepEnabled(false)

        -- 2020 时代专属白色口罩与红绿保供菜篮袋
        local maskNode = attachStyleMesh(cStyleRoot, "common_mask_2020", function(b)
            b:Add("vcol_matte", ChamferBoxGeometry(0.185, 0.088, 0.028, 0.012):Translate(0.0, 1.355, 0.185), { color = Color(0.95, 0.97, 0.99) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.010, 0.010, 0.15, 0.003):Translate(-0.105, 1.365, 0.108), { color = Color(0.86, 0.88, 0.92) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.010, 0.010, 0.15, 0.003):Translate(0.105, 1.365, 0.108), { color = Color(0.86, 0.88, 0.92) })
        end)
        maskNode:SetDeepEnabled(false)

        local bagCol = (i % 2 == 1) and Color(0.20, 0.62, 0.34) or Color(0.84, 0.26, 0.22)
        local bagKey = (i % 2 == 1) and "common_supply_bag_green" or "common_supply_bag_red"
        local bagNode = attachStyleMesh(cStyleRoot, bagKey, function(b)
            b:Add("vcol_matte", ChamferBoxGeometry(0.16, 0.24, 0.22, 0.025):Translate(-0.33, 0.56, 0.06), { color = bagCol })
            b:Add("vcol_matte", SphereGeometry(0.065, 8, 6):Translate(-0.33, 0.70, 0.05), { color = Color(0.30, 0.72, 0.28) })
            b:Add("vcol_matte", SphereGeometry(0.055, 8, 6):Translate(-0.31, 0.71, 0.11), { color = Color(0.92, 0.42, 0.18) })
        end)
        bagNode:SetDeepEnabled(false)

        cNode:SetDeepEnabled(false)

        ---@type CustomerPoolAgent
        local cAgent = {
            poolIndex = i,
            id = 0,
            active = false,
            state = "idle",
            node = cNode,
            modelNode = cModelNode,
            baseModelScale = cBaseScale,
            styleRoot = cStyleRoot,
            styleNodes = styleNodes,
            activeStyleKey = tpl.key,
            eraMaskNode = maskNode,
            eraBagNode = bagNode,
            slotHandles = cSlotHandles,
            fsm = cFsm,
            outfitTarget = cSlotHandles.outfitTarget,
            outfitMat = cTopMat,
            bottomMat = cBottomMat,
            hairMat = cHairMat,
            shoeMat = cShoeMat,
            templateIndex = tplIdx,
            stylePhase = i * 1.15,
            queueSlot = 0,
            waypoints = {},
            wpIndex = 1,
            speed = 2.4,
            order = nil,
            patience = 45.0,
            maxPatience = 45.0,
            isLinMo = false,
            vipId = nil,
            viralId = nil,
            viralDef = nil,
            leaveTimer = 0.0,
        }
        table.insert(self.customers_, cAgent)
    end

    return self
end

--- 为顾客槽位应用指定索引的 CROWD_TEMPLATES 造型（体型 + 4 层材质 + 3D 挂件）
---@param c CustomerPoolAgent
---@param tplIdx integer
function NpcAgentManagerInstance:_applyCustomerTemplate(c, tplIdx)
    local tpl = CROWD_TEMPLATES[tplIdx] or CROWD_TEMPLATES[1]
    ---@cast tpl CrowdTemplateSpec
    c.templateIndex = tplIdx
    c.activeStyleKey = tpl.key
    c.outfitMat = MaterialLibrary.GetOutfitMaterial(tpl.top[1], tpl.top[2], tpl.top[3])
    c.bottomMat = MaterialLibrary.GetOutfitMaterial(tpl.bottom[1], tpl.bottom[2], tpl.bottom[3])
    c.hairMat = MaterialLibrary.GetOutfitMaterial(tpl.hair[1], tpl.hair[2], tpl.hair[3])
    c.shoeMat = MaterialLibrary.GetOutfitMaterial(tpl.shoes[1], tpl.shoes[2], tpl.shoes[3])

    local sx, sy, sz = tpl.scale[1], tpl.scale[2], tpl.scale[3]
    c.modelNode.scale = Vector3(c.baseModelScale.x * sx, c.baseModelScale.y * sy, c.baseModelScale.z * sz)
    c.styleRoot.scale = Vector3(sx, sy, sz)
    applySlotMaterials(c.slotHandles, c.outfitMat, c.bottomMat, c.hairMat, c.shoeMat)
    if c.active then
        syncCustomerVisualNodes(c, self.eraYear_)
    end
end

--- 赛道 C 核心：随 6 大篇章年份切换全街区路人年代装束、2020 口罩/保供袋与核心 NPC 年代造型（如 2020 陆志远）
---@param year integer
function NpcAgentManagerInstance:ApplyEraVisuals(year)
    local yr = math.floor(tonumber(year) or self.eraYear_ or 2015)
    self.eraYear_ = yr

    -- 1. 刷新核心具名 NPC 的年代专属子挂件（如 2020 陆志远松领带、室外口罩）
    for _, id in ipairs(self.namedOrder_) do
        local a = self.namedNpcs_[id]
        if a ~= nil and a.visible then
            syncNamedEraSubNodes(a, yr)
        end
    end

    -- 2. 按篇章切换顾客池 7 个槽位的差异化年代人群阵容（2015 学生党 -> 2018 直播/骑手 -> 2020 口罩保供 -> 2023 耳机极客 -> 2030/35 风衣市民）
    local castKey = resolveEraCastKey(yr)
    local cast = ERA_CROWD_CAST[castKey] or ERA_CROWD_CAST.era_2015
    for i, c in ipairs(self.customers_) do
        local tplIdx = cast[((i - 1) % #cast) + 1] or 1
        if c.vipId == nil then
            self:_applyCustomerTemplate(c, tplIdx)
        elseif c.active then
            syncCustomerVisualNodes(c, yr)
        end
    end
end

--- 获取命名 NPC 节点
---@param npcId string
---@return Node|nil
function NpcAgentManagerInstance:GetNpcNode(npcId)
    local a = self.namedNpcs_[npcId]
    return a and a.node or nil
end

--- 获取命名 NPC 头顶气泡锚点世界坐标 (Y + 2.15m)
---@param npcId string
---@return Vector3|nil
function NpcAgentManagerInstance:GetNpcHeadWorldPos(npcId)
    local a = self.namedNpcs_[npcId]
    if a == nil or not a.visible then
        return nil
    end
    local p = a.node.position
    return Vector3(p.x, p.y + 2.15, p.z)
end

--- 返回所有当前可见 NPC 的世界锚点表（供 WorldOverlay 投射头顶 !/? 标）
---@return { id: string, name: string, pos: Vector3, headPos: Vector3 }[]
function NpcAgentManagerInstance:GetVisibleNpcAnchors()
    local list = {}
    for _, id in ipairs(self.namedOrder_) do
        local a = self.namedNpcs_[id]
        if a ~= nil and a.visible then
            local p = a.node.position
            table.insert(list, {
                id = a.id,
                name = a.name,
                pos = Vector3(p.x, p.y, p.z),
                headPos = Vector3(p.x, p.y + 2.15, p.z),
            })
        end
    end
    return list
end

--- 移动并朝向某命名 NPC（保留初始 homePos 不被覆盖，便于重置与切回）
---@param npcId string
---@param x number
---@param z number
---@param yaw? number
function NpcAgentManagerInstance:SetNpcPosition(npcId, x, z, yaw)
    local a = self.namedNpcs_[npcId]
    if a == nil then
        return
    end
    a.patrolEnabled = false
    a.patrolPausedForPlayer = false
    a.patrolResumeTimer = 0.0
    a.currentPos = Vector3(x, 0.0, z)
    a.node.position = a.currentPos
    if yaw ~= nil then
        a.yaw = yaw
        a.node.rotation = Quaternion(0.0, yaw, 0.0)
    end
end

--- 开关某命名 NPC 的自动巡逻
---@param npcId string
---@param enabled boolean
function NpcAgentManagerInstance:SetNpcPatrolEnabled(npcId, enabled)
    local a = self.namedNpcs_[npcId]
    if a ~= nil then
        a.patrolEnabled = (enabled == true) and (a.patrolPoints ~= nil and #a.patrolPoints >= 2)
        if not a.patrolEnabled then
            a.patrolPausedForPlayer = false
            a.patrolResumeTimer = 0.0
        end
    end
end

--- 开关某命名 NPC 的章节激活权限
---@param npcId string
---@param enabled boolean
function NpcAgentManagerInstance:SetNpcEnabled(npcId, enabled)
    local a = self.namedNpcs_[npcId]
    if a == nil then
        return
    end
    a.chapterEnabled = (enabled == true)
    applyNpcVisibility(a, a.chapterEnabled, self.eraYear_)
end

--- 同步年代状态（2018 唤醒探店博主阿柒；回到 2015 重开时彻底禁用并复位阿柒；同步调用 ApplyEraVisuals）
---@param year integer
function NpcAgentManagerInstance:SetEra(year)
    self.eraYear_ = math.floor(tonumber(year) or 2015)
    local aqi = self.namedNpcs_.a_qi
    if self.eraYear_ >= 2018 then
        if aqi ~= nil then
            aqi.patrolEnabled = (aqi.patrolPoints ~= nil and #aqi.patrolPoints >= 2)
            aqi.patrolPausedForPlayer = false
            aqi.patrolResumeTimer = 0.0
        end
        self:SetNpcEnabled("a_qi", true)
    else
        self:SetNpcEnabled("a_qi", false)
        if aqi ~= nil then
            aqi.currentPos = Vector3(aqi.homePos.x, aqi.homePos.y, aqi.homePos.z)
            aqi.yaw = aqi.homeYaw
            aqi.node.position = aqi.currentPos
            aqi.node.rotation = Quaternion(0.0, aqi.homeYaw, 0.0)
            aqi.patrolIndex = 2
            aqi.patrolWait = 0.0
            aqi.patrolPausedForPlayer = false
            aqi.patrolResumeTimer = 0.0
            aqi.patrolEnabled = (aqi.patrolPoints ~= nil and #aqi.patrolPoints >= 2)
        end
    end
    self:ApplyEraVisuals(self.eraYear_)
end

--- MQ_06 雨夜苏念撑透明伞赶到摊位旁提醒；晴天退回纪念碑安全位并持久化收伞
---@param active boolean
function NpcAgentManagerInstance:SetSuNianRainRescue(active)
    local su = self.namedNpcs_.su_nian
    if su == nil then
        return
    end
    if active then
        su.chapterEnabled = true
        su.accessoryEnabled = true
        local rescuePos = su.altPos or Vector3(-16.5, 0.0, 4.6)
        self:SetNpcPosition("su_nian", rescuePos.x, rescuePos.z, su.altYaw or -120.0)
        applyNpcVisibility(su, true, self.eraYear_)
    else
        su.accessoryEnabled = false
        self:SetNpcPosition("su_nian", su.homePos.x, su.homePos.z, su.homeYaw or 140.0)
        if su.accessoryNode ~= nil then
            su.accessoryNode:SetDeepEnabled(false)
        end
    end
end

--- 老周交车后移至 B 区茶座安全外移位（默认读 npcs_m0.alt_pos = (-10.4, 0, 14.0)）
---@param atTeaCorner boolean
function NpcAgentManagerInstance:SetLaoZhouAtTeaCorner(atTeaCorner)
    local lz = self.namedNpcs_.lao_zhou
    if lz == nil then
        return
    end
    if atTeaCorner then
        local dst = lz.altPos or Vector3(-10.4, 0.0, 14.0)
        self:SetNpcPosition("lao_zhou", dst.x, dst.z, lz.altYaw or -90.0)
    else
        self:SetNpcPosition("lao_zhou", lz.homePos.x, lz.homePos.z, lz.homeYaw or 115.0)
    end
end

--- 周子杰在极光咖啡馆露天座 <-> 孵化楼 101 槽 1 安全位切换（alt_pos = (16.0, 0, 8.5)）
---@param atOffice boolean
function NpcAgentManagerInstance:SetZhouZijieAtOffice(atOffice)
    local zj = self.namedNpcs_.zhou_zijie
    if zj == nil then
        return
    end
    if atOffice then
        local dst = zj.altPos or Vector3(16.0, 0.0, 8.5)
        self:SetNpcPosition("zhou_zijie", dst.x, dst.z, zj.altYaw or 180.0)
    else
        self:SetNpcPosition("zhou_zijie", zj.homePos.x, zj.homePos.z, zj.homeYaw or -90.0)
    end
end

--- 陈小满入职/未入职切换（true=孵化楼槽 2 旁安全位 (21.8,0,8.4)；false=复位回招聘亭外 (11.0,0,17.3)）
---@param hired boolean
function NpcAgentManagerInstance:SetChenXiaomanHired(hired)
    local cm = self.namedNpcs_.chen_xiaoman
    if cm == nil then
        return
    end
    if hired then
        self.chenHired_ = true
        cm.chapterEnabled = true
        local dst = cm.altPos or Vector3(21.8, 0.0, 8.4)
        self:SetNpcPosition("chen_xiaoman", dst.x, dst.z, cm.altYaw or -90.0)
        applyNpcVisibility(cm, true, self.eraYear_)
    else
        local cur = cm.node.position
        local dx = cur.x - cm.homePos.x
        local dz = cur.z - cm.homePos.z
        local movedAway = self.chenHired_ or (dx * dx + dz * dz > 0.25)
        self.chenHired_ = false
        cm.chapterEnabled = false
        if movedAway then
            self:SetNpcPosition("chen_xiaoman", cm.homePos.x, cm.homePos.z, cm.homeYaw or 180.0)
            applyNpcVisibility(cm, false, self.eraYear_)
        end
    end
end

--- 开关 MQ_07 兼职 3D 学弟帮工
---@param active boolean
function NpcAgentManagerInstance:SetParttimeHelperActive(active)
    self.helperActive_ = (active == true)
    if self.helperNode_ ~= nil then
        self.helperNode_:SetDeepEnabled(self.helperActive_)
    end
end

---@return Vector3|nil
function NpcAgentManagerInstance:GetHelperHeadWorldPos()
    if not self.helperActive_ or self.helperNode_ == nil then
        return nil
    end
    local p = self.helperNode_.position
    return Vector3(p.x, p.y + 2.1, p.z)
end

--- 从对象池生成 1 位沿街走来排队的 3D 顾客（自动应用差异化年代造型或 VIP 林默/陆志远专属 3D 装束）
---@param orderInfo table { sku_id, name, price, is_lin_mo?, vip_id?, patience?, instant_at_slot? }
---@return integer|nil customerId
function NpcAgentManagerInstance:SpawnCustomer(orderInfo)
    local freeSlot = 0
    for s = 1, #self.queueSlots_ do
        if self.queueOccupancy_[s] == nil then
            freeSlot = s
            break
        end
    end
    if freeSlot == 0 then
        return nil
    end

    ---@type CustomerPoolAgent|nil
    local agent = nil
    for _, c in ipairs(self.customers_) do
        if not c.active then
            agent = c
            break
        end
    end
    if agent == nil then
        return nil
    end

    local cid = self.nextCustomerId_
    self.nextCustomerId_ = self.nextCustomerId_ + 1
    local slotPos = self.queueSlots_[freeSlot]
    if slotPos == nil then
        return nil
    end
    local vipId = (type(orderInfo) == "table" and (orderInfo.vip_id or orderInfo.customer_id)) or nil
    local isLinMo = (orderInfo and orderInfo.is_lin_mo == true) or (vipId == "lin_mo")
    if isLinMo and vipId == nil then
        vipId = "lin_mo"
    end

    agent.id = cid
    agent.active = true
    agent.queueSlot = freeSlot
    agent.order = orderInfo
    agent.maxPatience = tonumber(orderInfo and orderInfo.patience) or 55.0
    agent.patience = agent.maxPatience
    agent.isLinMo = isLinMo
    agent.vipId = vipId
    agent.viralId = (type(orderInfo) == "table" and type(orderInfo.viral_id) == "string") and orderInfo.viral_id or nil
    agent.viralDef = (type(orderInfo) == "table" and type(orderInfo.viral_def) == "table") and orderInfo.viral_def or nil
    agent.speed = (isLinMo or vipId ~= nil or agent.viralId ~= nil) and 3.3 or 2.4
    agent.leaveTimer = 0.0

    -- O(1) 切换 VIP 专属 3D 装束或当季年代路人模板
    if isLinMo then
        agent.activeStyleKey = "vip_lin_mo"
        agent.modelNode.scale = Vector3(agent.baseModelScale.x * 0.95, agent.baseModelScale.y * 0.99, agent.baseModelScale.z * 0.95)
        agent.styleRoot.scale = Vector3(0.95, 0.99, 0.95)
        applySlotMaterials(agent.slotHandles, self.linMoTopMat_, self.linMoBottomMat_, self.linMoHairMat_, self.linMoShoeMat_)
    elseif vipId == "lu_zhiyuan" then
        agent.activeStyleKey = "vip_lu_zhiyuan"
        agent.modelNode.scale = Vector3(agent.baseModelScale.x * 1.08, agent.baseModelScale.y * 1.08, agent.baseModelScale.z * 1.06)
        agent.styleRoot.scale = Vector3(1.08, 1.08, 1.06)
        applySlotMaterials(agent.slotHandles, self.luSuitTopMat_, self.luSuitBottomMat_, self.luHairMat_, self.luShoeMat_)
    else
        local castKey = resolveEraCastKey(self.eraYear_)
        local cast = ERA_CROWD_CAST[castKey] or ERA_CROWD_CAST.era_2015
        local tplIdx = cast[((agent.poolIndex - 1) % #cast) + 1] or 1
        self:_applyCustomerTemplate(agent, tplIdx)
    end

    if orderInfo and orderInfo.instant_at_slot then
        agent.node.position = Vector3(slotPos.x, 0.0, slotPos.z)
        agent.node.rotation = Quaternion(0.0, -90.0, 0.0)
        agent.state = "waiting"
        agent.waypoints = {}
        agent.wpIndex = 1
    else
        local spawnPt = isLinMo and Vector3(-6.0, 0.0, 3.0) or Vector3(-7.0, 0.0, -5.8)
        agent.node.position = spawnPt
        agent.waypoints = {
            Vector3(-12.2, 0.0, slotPos.z),
            Vector3(slotPos.x, 0.0, slotPos.z),
        }
        agent.wpIndex = 1
        agent.state = "approaching"
    end

    agent.node:SetDeepEnabled(true)
    syncCustomerVisualNodes(agent, self.eraYear_)
    self.queueOccupancy_[freeSlot] = agent
    return cid
end

--- 获取队首正在等餐的顾客（优先 1 号槽）
---@return { id: integer, node: Node, order: table|nil, patience: number, maxPatience: number, headPos: Vector3, isLinMo: boolean, vipId: string|nil, viralId: string|nil, viralDef: table|nil, queueSlot: integer }|nil
function NpcAgentManagerInstance:GetFrontCustomer()
    for s = 1, #self.queueSlots_ do
        local c = self.queueOccupancy_[s]
        if c ~= nil and c.active and c.state == "waiting" then
            local p = c.node.position
            return {
                id = c.id,
                node = c.node,
                order = c.order,
                patience = c.patience,
                maxPatience = c.maxPatience,
                headPos = Vector3(p.x, p.y + 2.18, p.z),
                isLinMo = c.isLinMo,
                vipId = c.vipId,
                viralId = c.viralId,
                viralDef = c.viralDef,
                queueSlot = c.queueSlot,
            }
        end
    end
    return nil
end

--- 获取所有排队中/接近中的顾客（供 WorldOverlay 投射点单气泡与耐心条）
---@return { id: integer, state: string, order: table|nil, patience: number, maxPatience: number, headPos: Vector3, isLinMo: boolean, vipId: string|nil, viralId: string|nil, viralDef: table|nil, queueSlot: integer }[]
function NpcAgentManagerInstance:GetWaitingCustomers()
    local list = {}
    for s = 1, #self.queueSlots_ do
        local c = self.queueOccupancy_[s]
        if c ~= nil and c.active and (c.state == "waiting" or c.state == "approaching") then
            local p = c.node.position
            table.insert(list, {
                id = c.id,
                state = c.state,
                order = c.order,
                patience = c.patience,
                maxPatience = c.maxPatience,
                headPos = Vector3(p.x, p.y + 2.18, p.z),
                isLinMo = c.isLinMo,
                vipId = c.vipId,
                viralId = c.viralId,
                viralDef = c.viralDef,
                queueSlot = c.queueSlot,
            })
        end
    end
    return list
end

--- 当前排队顾客数量
---@return integer
function NpcAgentManagerInstance:GetActiveCustomerCount()
    local n = 0
    for _, c in ipairs(self.customers_) do
        if c.active and (c.state == "waiting" or c.state == "approaching") then
            n = n + 1
        end
    end
    return n
end

--- 队列前移补位
function NpcAgentManagerInstance:_compactQueue()
    for s = 1, #self.queueSlots_ - 1 do
        if self.queueOccupancy_[s] == nil then
            for k = s + 1, #self.queueSlots_ do
                local nextCust = self.queueOccupancy_[k]
                if nextCust ~= nil and nextCust.active then
                    local slotTarget = self.queueSlots_[s]
                    if slotTarget ~= nil then
                        self.queueOccupancy_[k] = nil
                        self.queueOccupancy_[s] = nextCust
                        nextCust.queueSlot = s
                        nextCust.waypoints = { Vector3(slotTarget.x, 0.0, slotTarget.z) }
                        nextCust.wpIndex = 1
                        nextCust.state = "approaching"
                        break
                    end
                end
            end
        end
    end
end

--- 完成队首顾客出餐，顾客开心离场
---@return table|nil servedOrder, Vector3|nil worldPos
function NpcAgentManagerInstance:CompleteFrontCustomer()
    for s = 1, #self.queueSlots_ do
        local c = self.queueOccupancy_[s]
        if c ~= nil and c.active and c.state == "waiting" then
            local order = c.order
            local pos = Vector3(c.node.position.x, c.node.position.y + 1.4, c.node.position.z)
            self.queueOccupancy_[s] = nil
            c.queueSlot = 0
            c.state = "leaving"
            c.waypoints = { Vector3(-9.5, 0.0, 5.5), Vector3(-6.5, 0.0, -6.5) }
            c.wpIndex = 1
            c.speed = 2.8
            c.leaveTimer = 5.0
            self:_compactQueue()
            return order, pos
        end
    end
    return nil, nil
end

--- 清空全部顾客与林默（日结、读档或重开新局时彻底归零）
function NpcAgentManagerInstance:ClearCustomers()
    for s = 1, #self.queueSlots_ do
        self.queueOccupancy_[s] = nil
    end
    for _, c in ipairs(self.customers_) do
        c.active = false
        c.state = "idle"
        c.vipId = nil
        c.queueSlot = 0
        c.order = nil
        c.isLinMo = false
        c.patience = 45.0
        c.maxPatience = 45.0
        c.leaveTimer = 0.0
        c.waypoints = {}
        c.wpIndex = 1
        c.node:SetDeepEnabled(false)
    end
    self.lastExpiredCount_ = 0
    self.lastExpiredOrders_ = {}
    self.lastExpiredLinMo_ = false
    self.chenHired_ = false
end

--- 当前队列中是否仍有在场/赶来的林默急单顾客
---@return boolean
function NpcAgentManagerInstance:HasActiveLinMo()
    for _, c in ipairs(self.customers_) do
        if c.active and c.isLinMo and (c.state == "waiting" or c.state == "approaching") then
            return true
        end
    end
    return false
end

--- 取出并清空累计的顾客超时离队上报（供 StallGameplay3D:Update 消费复位 linMoActive_）
---@return integer expiredCount, table[] expiredOrders, boolean expiredLinMo
function NpcAgentManagerInstance:ConsumeExpiredInfo()
    local count = self.lastExpiredCount_
    local orders = self.lastExpiredOrders_
    local linMo = self.lastExpiredLinMo_
    self.lastExpiredCount_ = 0
    self.lastExpiredOrders_ = {}
    self.lastExpiredLinMo_ = false
    return count, orders, linMo
end

--- 按 28m 距离与 <=15 骨骼硬上限执行动态跨区休眠
---@param playerPos Vector3|nil
function NpcAgentManagerInstance:_enforceSkeletonBudget(playerPos)
    local sleepDistSq = GameConfig.BUDGET.SleepDistance * GameConfig.BUDGET.SleepDistance
    local activePool = self.helperActive_ and 1 or 0
    for _, c in ipairs(self.customers_) do
        if c.active then
            local cVis = true
            if playerPos ~= nil then
                local dx = c.node.position.x - playerPos.x
                local dz = c.node.position.z - playerPos.z
                if (dx * dx + dz * dz) > sleepDistSq then
                    cVis = false
                end
            end
            c.node:SetDeepEnabled(cVis)
            if cVis then
                syncCustomerVisualNodes(c, self.eraYear_)
                activePool = activePool + 1
            end
        end
    end

    if self.helperNode_ ~= nil and self.helperActive_ then
        local hVis = true
        if playerPos ~= nil then
            local dx = self.helperPos_.x - playerPos.x
            local dz = self.helperPos_.z - playerPos.z
            if (dx * dx + dz * dz) > sleepDistSq then
                hVis = false
            end
        end
        self.helperNode_:SetDeepEnabled(hVis)
        if not hVis then
            activePool = activePool - 1
        end
    end

    local remainingForNamed = math.max(0, GameConfig.BUDGET.MaxActiveAnimatedModels - 1 - activePool)
    local maxNamed = math.min(GameConfig.BUDGET.MaxActiveNamedNpcs, remainingForNamed)

    ---@type { agent: NamedNpcAgent, distSq: number }[]
    local candidates = {}
    for _, id in ipairs(self.namedOrder_) do
        local a = self.namedNpcs_[id]
        if a ~= nil then
            local distSq = 0.0
            if playerPos ~= nil then
                local dx = a.node.position.x - playerPos.x
                local dz = a.node.position.z - playerPos.z
                distSq = dx * dx + dz * dz
            end
            local inRange = (playerPos == nil) or (distSq <= sleepDistSq)
            local eligible = a.chapterEnabled or ((id == "chen_xiaoman" or id == "lu_zhiyuan") and distSq <= 22.0 * 22.0)
            if eligible and inRange then
                table.insert(candidates, { agent = a, distSq = distSq })
            else
                if a.visible then
                    applyNpcVisibility(a, false, self.eraYear_)
                end
            end
        end
    end

    table.sort(candidates, function(x, y)
        return x.distSq < y.distSq
    end)

    local shownNamed = 0
    for i, item in ipairs(candidates) do
        local show = (i <= maxNamed)
        if item.agent.visible ~= show then
            applyNpcVisibility(item.agent, show, self.eraYear_)
        elseif show then
            if item.agent.accessoryNode ~= nil then
                local wantAcc = (item.agent.accessoryEnabled == true)
                if item.agent.accessoryNode.enabled ~= wantAcc then
                    item.agent.accessoryNode:SetDeepEnabled(wantAcc)
                end
            end
            syncNamedEraSubNodes(item.agent, self.eraYear_)
        end
        if show then
            shownNamed = shownNamed + 1
        end
    end

    self.activeSkeletonCount_ = 1 + activePool + shownNamed
end

--- 每帧更新巡逻 NPC、服饰自然呼吸律动、顾客移动排队耐心与 28m 骨骼预算裁剪
---@param dt number
---@param playerPos Vector3|nil
---@param opts? { pausePatience?: boolean }
---@return integer expiredCount 本帧因耐心耗尽离开的顾客数
---@return table[] expiredOrders 本帧超时离队订单列表 ({ id, isLinMo, order })
---@return boolean expiredLinMo 本帧是否有林默急单超时离队
function NpcAgentManagerInstance:Update(dt, playerPos, opts)
    self.elapsed_ = self.elapsed_ + dt
    local pausePatience = (type(opts) == "table" and opts.pausePatience == true)
    local expiredCount = 0
    ---@type table[]
    local expiredOrders = {}
    local expiredLinMo = false

    -- 1. 巡逻型命名 NPC + 全部可见命名 NPC 的轻柔呼吸起伏
    for _, id in ipairs(self.namedOrder_) do
        local a = self.namedNpcs_[id]
        if a ~= nil and a.visible then
            if a.styleRoot ~= nil then
                local breathY = math.sin(self.elapsed_ * 2.1 + a.stylePhase) * 0.010
                a.styleRoot.position = Vector3(0.0, breathY, 0.0)
            end
            if a.patrolEnabled and a.patrolPoints ~= nil and #a.patrolPoints >= 2 then
                local cur = a.node.position
                if playerPos ~= nil then
                    local pdx = playerPos.x - cur.x
                    local pdz = playerPos.z - cur.z
                    local pDistSq = pdx * pdx + pdz * pdz
                    if pDistSq < PATROL_PAUSE_DIST_SQ then
                        a.patrolPausedForPlayer = true
                        a.patrolResumeTimer = PATROL_RESUME_HYSTERESIS
                    elseif a.patrolPausedForPlayer then
                        if pDistSq > PATROL_RESUME_DIST_SQ then
                            a.patrolResumeTimer = a.patrolResumeTimer - dt
                            if a.patrolResumeTimer <= 0.0 then
                                a.patrolPausedForPlayer = false
                                a.patrolResumeTimer = 0.0
                            end
                        else
                            a.patrolResumeTimer = PATROL_RESUME_HYSTERESIS
                        end
                    end
                elseif a.patrolPausedForPlayer then
                    a.patrolResumeTimer = a.patrolResumeTimer - dt
                    if a.patrolResumeTimer <= 0.0 then
                        a.patrolPausedForPlayer = false
                        a.patrolResumeTimer = 0.0
                    end
                end

                if a.patrolPausedForPlayer then
                    if a.fsm ~= nil then
                        a.fsm:SetFloat("moveSpeed", 0.0)
                    end
                    if playerPos ~= nil then
                        local fdx = playerPos.x - cur.x
                        local fdz = playerPos.z - cur.z
                        if (fdx * fdx + fdz * fdz) > 0.001 then
                            local faceYaw = math.deg(math.atan(fdx, fdz))
                            a.yaw = faceYaw
                            a.node.rotation = Quaternion(0.0, faceYaw, 0.0)
                        end
                    end
                elseif a.patrolWait > 0.0 then
                    a.patrolWait = a.patrolWait - dt
                    if a.fsm ~= nil then
                        a.fsm:SetFloat("moveSpeed", 0.0)
                    end
                else
                    local target = a.patrolPoints[a.patrolIndex]
                    if target ~= nil then
                        local dx = target.x - cur.x
                        local dz = target.z - cur.z
                        local dist = math.sqrt(dx * dx + dz * dz)
                        if dist < 0.35 then
                            local waitDur = (a.patrolWaits and a.patrolWaits[a.patrolIndex]) or 5.0
                            a.patrolIndex = (a.patrolIndex % #a.patrolPoints) + 1
                            a.patrolWait = waitDur
                            if a.fsm ~= nil then
                                a.fsm:SetFloat("moveSpeed", 0.0)
                            end
                        else
                            local step = math.min(dist, a.patrolSpeed * dt)
                            local nx = dx / dist
                            local nz = dz / dist
                            local nextPos = Vector3(cur.x + nx * step, 0.0, cur.z + nz * step)
                            a.currentPos = nextPos
                            a.node.position = nextPos
                            a.yaw = math.deg(math.atan(nx, nz))
                            a.node.rotation = Quaternion(0.0, a.yaw, 0.0)
                            if a.fsm ~= nil then
                                a.fsm:SetFloat("moveSpeed", a.patrolSpeed)
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2. 顾客池移动、自然呼吸与等餐耐心
    for _, c in ipairs(self.customers_) do
        if c.active then
            if c.styleRoot ~= nil then
                local freq = (c.state == "approaching" or c.state == "leaving") and 7.5 or 2.2
                local amp = (c.state == "approaching" or c.state == "leaving") and 0.018 or 0.009
                c.styleRoot.position = Vector3(0.0, math.sin(self.elapsed_ * freq + c.stylePhase) * amp, 0.0)
            end
            if c.state == "approaching" or c.state == "leaving" then
                local wp = c.waypoints[c.wpIndex]
                if wp ~= nil then
                    local cur = c.node.position
                    local dx = wp.x - cur.x
                    local dz = wp.z - cur.z
                    local dist = math.sqrt(dx * dx + dz * dz)
                    if dist < 0.25 then
                        c.wpIndex = c.wpIndex + 1
                        if c.wpIndex > #c.waypoints then
                            if c.state == "approaching" then
                                c.state = "waiting"
                                c.node.position = Vector3(wp.x, 0.0, wp.z)
                                c.node.rotation = Quaternion(0.0, -90.0, 0.0)
                                if c.fsm ~= nil then
                                    c.fsm:SetFloat("moveSpeed", 0.0)
                                end
                            else
                                c.active = false
                                c.state = "idle"
                                c.isLinMo = false
                                c.vipId = nil
                                c.order = nil
                                c.node:SetDeepEnabled(false)
                            end
                        end
                    else
                        local step = math.min(dist, c.speed * dt)
                        local nx = dx / dist
                        local nz = dz / dist
                        c.node.position = Vector3(cur.x + nx * step, 0.0, cur.z + nz * step)
                        c.node.rotation = Quaternion(0.0, math.deg(math.atan(nx, nz)), 0.0)
                        if c.fsm ~= nil then
                            c.fsm:SetFloat("moveSpeed", c.speed)
                        end
                    end
                end
                if c.state == "leaving" then
                    c.leaveTimer = c.leaveTimer - dt
                    if c.leaveTimer <= 0.0 then
                        c.active = false
                        c.state = "idle"
                        c.isLinMo = false
                        c.vipId = nil
                        c.order = nil
                        c.node:SetDeepEnabled(false)
                    end
                end
            elseif c.state == "waiting" then
                if c.fsm ~= nil then
                    c.fsm:SetFloat("moveSpeed", 0.0)
                end
                if not pausePatience then
                    c.patience = c.patience - dt
                    if c.patience <= 0.0 then
                        if c.queueSlot > 0 then
                            self.queueOccupancy_[c.queueSlot] = nil
                        end
                        local wasLinMo = (c.isLinMo == true)
                        local expEntry = {
                            id = c.id,
                            isLinMo = wasLinMo,
                            order = c.order,
                        }
                        table.insert(expiredOrders, expEntry)
                        table.insert(self.lastExpiredOrders_, expEntry)
                        self.lastExpiredCount_ = self.lastExpiredCount_ + 1
                        if wasLinMo then
                            expiredLinMo = true
                            self.lastExpiredLinMo_ = true
                        end
                        c.queueSlot = 0
                        c.isLinMo = false
                        c.vipId = nil
                        c.order = nil
                        c.state = "leaving"
                        c.waypoints = { Vector3(-7.0, 0.0, -5.8) }
                        c.wpIndex = 1
                        c.leaveTimer = 4.0
                        expiredCount = expiredCount + 1
                        self:_compactQueue()
                    end
                end
            end
        end
    end

    -- 3. 兼职 3D 帮工轻微工作摇摆
    if self.helperActive_ and self.helperNode_ ~= nil then
        local sway = math.sin(self.elapsed_ * 4.5) * 8.0
        self.helperNode_.rotation = Quaternion(0.0, -90.0 + sway, 0.0)
    end

    -- 4. 每 0.25s 校验 28m 休眠与 <=15 活跃骨骼预算
    self.cullTimer_ = self.cullTimer_ + dt
    if self.cullTimer_ >= 0.25 then
        self.cullTimer_ = 0.0
        self:_enforceSkeletonBudget(playerPos)
    end

    return expiredCount, expiredOrders, expiredLinMo
end

--- 立即刷新休眠裁剪（供瞬移/截图预设后立刻生效）
---@param playerPos Vector3|nil
function NpcAgentManagerInstance:RefreshVisibility(playerPos)
    self:_enforceSkeletonBudget(playerPos)
end

--- 获取当前场景活跃骨骼角色数（主角 + 可见命名 NPC + 可见顾客/帮工，始终 <= 15）
---@return integer
function NpcAgentManagerInstance:GetActiveSkeletonCount()
    return self.activeSkeletonCount_
end

return NpcAgentManager
