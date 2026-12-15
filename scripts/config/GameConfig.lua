-- ============================================================================
-- scripts/config/GameConfig.lua
-- 《如果当年》Phase 1 3D 世界全局配置：相机 5 模式、角色物理参数、性能预算、
-- 实查内置 PBR UUID、CascadeParticle 路径与 AI 英雄道具热替换锚点配置
-- ============================================================================

---@class CameraModePreset
---@field distance number
---@field offset Vector3
---@field fov number
---@field defaultPitch number
---@field minPitch number
---@field maxPitch number

---@class GameConfigModule
local GameConfig = {}

GameConfig.TITLE = "如果当年 · 2015 毕业街区 3D"

-- 相机 5 模式配置（用于 ThirdPersonCamera.Create）
---@type table<string, CameraModePreset>
GameConfig.CAMERA_MODES = {
    explore = {
        distance = 9.0,
        offset = Vector3(0.0, 1.85, 0.0),
        fov = 48.0,
        defaultPitch = 30.0,
        minPitch = 12.0,
        maxPitch = 58.0,
    },
    stall_work = {
        distance = 4.9,
        offset = Vector3(0.35, 1.55, 0.0),
        fov = 44.0,
        defaultPitch = 26.0,
        minPitch = 14.0,
        maxPitch = 46.0,
    },
    office_build = {
        distance = 12.6,
        offset = Vector3(0.0, 1.4, 0.0),
        fov = 46.0,
        defaultPitch = 48.0,
        minPitch = 34.0,
        maxPitch = 65.0,
    },
    dialogue = {
        distance = 3.6,
        offset = Vector3(0.35, 1.5, 0.0),
        fov = 39.0,
        defaultPitch = 15.0,
        minPitch = 4.0,
        maxPitch = 30.0,
    },
    era_flyover = {
        distance = 22.0,
        offset = Vector3(0.0, 2.5, 0.0),
        fov = 52.0,
        defaultPitch = 38.0,
        minPitch = 18.0,
        maxPitch = 62.0,
    },
}

GameConfig.CAMERA_TRANSITION_SPEED = 7.0
GameConfig.CAMERA_NEAR_CLIP = 0.1
GameConfig.CAMERA_FAR_CLIP = 260.0

-- 主角与人形角色资产（经工程实查验证）
GameConfig.PLAYER = {
    Prefab = "DefaultMale/DefaultMale.prefab",
    FallbackModel = "Platforms/Models/BetaLowpoly/Beta.mdl",
    FallbackMaterials = {
        "Platforms/Materials/BetaBody_MAT.xml",
        "Platforms/Materials/BetaBody_MAT.xml",
        "Platforms/Materials/BetaJoints_MAT.xml",
    },
    NormalFSM = "urhox-libs/Animation/FSM/DefaultMale_Normal.fsm",
    Radius = 0.35,
    Height = 1.8,
    WalkSpeed = 2.6,
    RunSpeed = 4.6,
    JumpSpeed = 6.2,
    RotationSpeed = 900.0,
    StepHeight = 0.4,
    AirControlFactor = 0.45,
    EnableWalkMode = false,
    WorldClamp = {
        minX = -28.4,
        maxX = 28.4,
        minZ = -28.4,
        maxZ = 28.4,
    },
}

-- 移动端性能硬预算（与 01-3d-tech-architecture.md §5.1 严格一致）
GameConfig.BUDGET = {
    MaxActiveAnimatedModels = 15,
    MaxActiveNamedNpcs = 6,
    MaxCustomerPool = 8,
    SleepDistance = 28.0,
    StaticMergeCellSize = 16.0,
    StaticMergeInstanceThreshold = 8,
    TextureBakerMaxSize = 512,
    ShadowMapSize = 1024,
    MaxPointLights = 7,
    DecalAtlasSize = 2048,
}

-- 引擎内置 PBR 预制材质库 UUID（经 .agents/skills/materials/SKILL.md 实查）
---@type table<string, string>
GameConfig.BUILTIN_MATERIALS = {
    StonePaving01 = "uuid://GSN7IaGGBlvP2Xk_zX9UQyuq",
    StonePaving02 = "uuid://DBZayTa0xAHpg9NRUkG4HLIs",
    UrbanSidewalk01 = "uuid://DKmYSWaMUJO6PDtihBbjHUQj",
    TerracottaFloor01 = "uuid://GLSXwQ8eqB8Tr-PKSCvyApps",
    BlockFlooring01 = "uuid://Hw7_CePj4QdSOcXIloCyqlTu",
    Grass01 = "uuid://EFSiAWPsKtpGQpTAGBbflyyK",
    BrickWall01 = "uuid://DXjwQX_lcF60zC4F9y9yAyG_",
    BrickWall02 = "uuid://Fzw34Qw1kcxpkzjPX6twIfjx",
    Concrete01 = "uuid://Gm0CwVtSclGB7uj0Zs_eP8Gs",
    Concrete02 = "uuid://GMR70cPvbaF6F8SvtDto--G_",
    Plaster01 = "uuid://DSu7mcyfcXMfcpmHSWtv4KUm",
    Granite01 = "uuid://G64DiYIxPI0vUeNTwq2F9B6I",
    Marble01 = "uuid://HndW0W0ASO7zyBNhRXFeCwdL",
    Metal01 = "uuid://D9QYQXRhlgGnRlDw8jDNGTya",
    Metal02 = "uuid://Cis1sX30rhdTXVgC4QEwquGW",
    Metal03 = "uuid://FZIHOeDP_05jbHvpVhZaH2n9",
    Wood01 = "uuid://DdH4-Su6Cppk8qaKI2AiCLs-",
    WoodenFence01 = "uuid://DoyqwWBUuF1yLRwH3fXFZYdV",
    WoodParquet01 = "uuid://G43HiRFgrh9VScIcXnDO4xGs",
    Leather01 = "uuid://BtiNefgEFw9WIRIi6Mflh8ik",
    NavyChino01 = "uuid://FsRPCfK_BAj7uc2vemxZwSA8",
    Glass01 = "uuid://Ex1LOem8FjFM7P9QTfyGjOTn",
    CarbonFiber01 = "uuid://CvRSGW0wN84mcboHjqgVj7m3",
    Rubber01 = "uuid://AkBCiS2MNfpI1vQqS6idJev_",
    SprayPainted01 = "uuid://BeeVGafEvOlO71Gx7t73Uf16",
}

-- CascadeParticle 3D 特效资源路径（相对 assets/ 资源根）
---@type table<string, string>
GameConfig.EFFECTS = {
    GrillSmoke = "Effects/GrillSmoke.effect",
    GrillSizzle = "Effects/GrillSizzle.effect",
    CoinBurst = "Effects/CoinBurst.effect",
    BuildUpgrade = "Effects/BuildUpgrade.effect",
    SummerRain = "Effects/SummerRain.effect",
}

-- create_3d_asset AI 英雄道具热替换路径（存在且合法时自动挂载，否则走精致 PropBuilder 版）
---@type table<string, { anchorName: string, modelPath: string, materialPath?: string, targetHeight?: number, targetMaxHoriz?: number, yawOffset?: number, yOffset?: number, scale?: number }>
GameConfig.HERO_PROP_SLOTS = {
    StallL1 = {
        anchorName = "HeroPropAnchor_StallL1",
        modelPath = "model/ad8c46fce00944249a1fae9b5b51e3ee/Meshes/ad8c46fce00944249a1fae9b5b51e3ee.mdl",
        materialPath = "model/ad8c46fce00944249a1fae9b5b51e3ee/Materials/ad8c46fce00944249a1fae9b5b51e3ee_00_tripo_material_cf692393-ff26-49e7-8f6e-576373d6e1c4.xml",
        targetMaxHoriz = 2.35,
        yawOffset = 0.0,
        yOffset = 0.0,
    },
    StallL2 = {
        anchorName = "HeroPropAnchor_StallL2",
        modelPath = "model/57d27449590c4ec09c8b0a835735d55d/Meshes/57d27449590c4ec09c8b0a835735d55d.mdl",
        materialPath = "model/57d27449590c4ec09c8b0a835735d55d/Materials/57d27449590c4ec09c8b0a835735d55d_00_tripo_material_3e1a6a8c-4a86-49e7-93f7-a7ba4d28d7f5.xml",
        targetHeight = 3.10,
        yawOffset = 0.0,
        yOffset = 0.0,
    },
    CafeBar = {
        anchorName = "HeroPropAnchor_CafeBar",
        modelPath = "model/ea97adc7e6d5497a9b766ee81c4bb93e/Meshes/ea97adc7e6d5497a9b766ee81c4bb93e.mdl",
        materialPath = "model/ea97adc7e6d5497a9b766ee81c4bb93e/Materials/ea97adc7e6d5497a9b766ee81c4bb93e_00_tripo_material_b6e04e0b-d91d-483f-89fa-c25220b5a62c.xml",
        targetMaxHoriz = 2.65,
        yawOffset = 0.0,
        yOffset = 0.0,
    },
    OfficeDesk = {
        anchorName = "HeroPropAnchor_OfficeDesk",
        modelPath = "model/05b7ca66f52c41f587a9afd2eab15912/Meshes/05b7ca66f52c41f587a9afd2eab15912.mdl",
        materialPath = "model/05b7ca66f52c41f587a9afd2eab15912/Materials/05b7ca66f52c41f587a9afd2eab15912_00_tripo_material_3dd5d08e-5e29-41e1-9ec9-d68d76ec4704.xml",
        targetMaxHoriz = 2.40,
        yawOffset = 90.0,
        yOffset = 0.0,
    },
}

-- 节点交互标签与合批排除标签
GameConfig.INTERACT_VAR = "InteractId"
GameConfig.INTERACT_KIND_VAR = "InteractKind"
GameConfig.NO_STATIC_MERGE_TAG = "NoStaticMerge"

-- 60m x 60m 默认关键坐标兜底（与 scripts/data/world_layout.lua 严格对齐）
GameConfig.DEFAULT_POINTS = {
    player_spawn = { x = 0.0, y = 0.0, z = -17.5, yaw = 0.0 },
    south_gate_arch = { x = 0.0, y = 0.0, z = -27.0 },
    luggage_west = { x = -3.5, y = 0.0, z = -22.5 },
    luggage_east = { x = 3.5, y = 0.0, z = -22.5 },
    laozhou_cart = { x = -14.0, y = 0.0, z = -18.0 },
    laozhou_start_pos = { x = -12.5, y = 0.0, z = -18.0 },
    job_board = { x = 11.0, y = 0.0, z = -18.0 },
    monument = { x = -9.5, y = 0.0, z = -12.5 },
    laochen_booth = { x = -11.5, y = 0.0, z = -7.0 },
    supply_point = { x = -24.5, y = 0.0, z = -6.0 },
    stall_build_pad = { x = -19.5, y = 0.0, z = 3.0 },
    stall_cook_ring = { x = -17.8, y = 0.0, z = 3.0 },
    stall_rain_awning = { x = -19.5, y = 0.0, z = 5.2 },
    stall_upgrade_pad = { x = -19.5, y = 0.0, z = 0.2 },
    stall_helper_pad = { x = -17.2, y = 0.0, z = 0.2 },
    stall_helper_work_pos = { x = -18.15, y = 0.0, z = 4.55 },
    meijie_stall = { x = -19.5, y = 0.0, z = 10.5 },
    nightmarket_neon_wall = { x = -24.5, y = 0.0, z = 14.5 },
    checkin_wall = { x = -24.5, y = 0.0, z = 14.5 },
    laozhou_teahouse = { x = -12.0, y = 0.0, z = 14.0 },
    laozhou_tea = { x = -12.0, y = 0.0, z = 14.0 },
    regret_lantern_corner = { x = -12.0, y = 0.0, z = 12.0 },
    aurora_cafe_main = { x = 22.0, y = 0.0, z = -4.0 },
    aurora_cafe_patio = { x = 13.5, y = 0.0, z = -4.0 },
    investor_corner = { x = 22.6, y = 0.0, z = -8.5 },
    incubator_office = { x = 20.0, y = 0.0, z = 10.0 },
    office_entrance = { x = 13.0, y = 0.0, z = 9.0 },
    office_slot_1 = { x = 16.0, y = 0.0, z = 7.5 },
    office_slot_2 = { x = 23.5, y = 0.0, z = 7.5 },
    office_slot_3 = { x = 16.0, y = 0.0, z = 13.0 },
    office_slot_4 = { x = 23.5, y = 0.0, z = 13.0 },
    study_room = { x = -17.0, y = 0.0, z = 23.0 },
    nebula_tower = { x = 0.0, y = 0.0, z = 24.0 },
    nebula_gate = { x = 0.0, y = 0.0, z = 19.0 },
    recruit_booth = { x = 11.0, y = 0.0, z = 19.5 },
    job_kiosk = { x = 11.0, y = 0.0, z = 19.5 },
    realty_shop = { x = 19.0, y = 0.0, z = 23.5 },
    crossroads = { x = 0.0, y = 0.0, z = 0.0 },
    bus_stop_west = { x = -6.5, y = 0.0, z = -6.5 },
    bus_stop_east = { x = 6.5, y = 0.0, z = -6.5 },
    era_led_screen = { x = 7.0, y = 0.0, z = 7.0 },
    era_stage_nw = { x = -7.0, y = 0.0, z = 7.0 },
    era_stage_se = { x = 7.0, y = 0.0, z = -8.5 },
}

-- 默认 7 盏无影夜市/街区点光源（独立于 LightGroup，ID 与 world_layout.STREET_LIGHTS 对齐）
---@type { id: string, x: number, y: number, z: number, r: number, g: number, b: number, range: number, brightness: number }[]
GameConfig.DEFAULT_STREET_LIGHTS = {
    { id = "light_south_gate", x = 0.0, y = 4.5, z = -26.0, r = 1.0, g = 0.82, b = 0.55, range = 14.0, brightness = 4.2 },
    { id = "light_player_stall", x = -18.5, y = 3.2, z = 3.0, r = 1.0, g = 0.62, b = 0.28, range = 13.5, brightness = 5.5 },
    { id = "light_meijie_stall", x = -18.5, y = 3.2, z = 11.0, r = 1.0, g = 0.55, b = 0.25, range = 10.5, brightness = 4.0 },
    { id = "light_aurora_cafe", x = 16.0, y = 3.5, z = -4.0, r = 1.0, g = 0.78, b = 0.45, range = 12.5, brightness = 4.2 },
    { id = "light_incubator_office", x = 20.0, y = 3.8, z = 10.0, r = 0.68, g = 0.86, b = 1.0, range = 14.5, brightness = 4.8 },
    { id = "light_crossroads_led", x = 5.5, y = 4.5, z = 5.5, r = 0.96, g = 0.42, b = 0.34, range = 14.5, brightness = 4.6 },
    { id = "light_nebula_north", x = 0.0, y = 5.5, z = 21.0, r = 0.75, g = 0.88, b = 1.0, range = 16.0, brightness = 4.5 },
}

-- 默认队列槽位（B 区夜市主角烤冷面摊前，朝 -X 面向摊位，间隔 1.2m）
---@type { x: number, y: number, z: number }[]
GameConfig.DEFAULT_QUEUE_SLOTS = {
    { x = -15.0, y = 0.0, z = 3.0 },
    { x = -15.0, y = 0.0, z = 1.8 },
    { x = -15.0, y = 0.0, z = 0.6 },
    { x = -15.0, y = 0.0, z = -0.6 },
    { x = -15.0, y = 0.0, z = -1.8 },
}

-- 辅助：把 {x,y,z} 表转为 Vector3
---@param p table|Vector3|nil
---@param fallbackX? number
---@param fallbackY? number
---@param fallbackZ? number
---@return Vector3
function GameConfig.ToVector3(p, fallbackX, fallbackY, fallbackZ)
    if p == nil then
        return Vector3(fallbackX or 0.0, fallbackY or 0.0, fallbackZ or 0.0)
    end
    if type(p) == "userdata" then
        return p --[[@as Vector3]]
    end
    local x = tonumber(p.x or p[1]) or (fallbackX or 0.0)
    local y = tonumber(p.y or p[2]) or (fallbackY or 0.0)
    local z = tonumber(p.z or p[3]) or (fallbackZ or 0.0)
    return Vector3(x, y, z)
end

return GameConfig
