-- scripts/data/world_layout.lua
-- 《如果当年》60m x 60m 3D「毕业街区」精确空间布局表（纯 Lua 5.4，零引擎/UI 依赖）
-- 坐标系：UrhoX 左手 Y-Up（+X 东/右，+Y 上，+Z 北/前），单位：米

local M = {}

M.WORLD_BOUNDS = {
    min_x = -30.0,
    max_x = 30.0,
    min_z = -30.0,
    max_z = 30.0,
    playable_min_x = -29.0,
    playable_max_x = 29.0,
    playable_min_z = -29.0,
    playable_max_z = 29.0,
    outer_city_radius = 38.0,
    sleep_distance = 28.0,
}

-- 有界外扩最大地图边界（严格固定 100m x 100m，绝不无限扩展）
M.OUTER_BOUNDS = {
    min_x = -48.0,
    max_x = 48.0,
    min_z = -48.0,
    max_z = 48.0,
    playable_min_x = -47.5,
    playable_max_x = 47.5,
    playable_min_z = -28.4,
    playable_max_z = 47.5,
}

-- 3 个风格与功能完全差异化的有界外扩街区（未解锁时街口竖立 3D 施工围挡）
M.OUTER_DISTRICTS = {
    west = {
        id = "west",
        zone_id = "west",
        name = "老城居民社区与售楼中心",
        short_name = "老城社区",
        subtitle = "暖黄砖墙居民楼 · 社区团购驿站 · 城市售楼中心",
        min_x = -48.0,
        max_x = -30.0,
        min_z = -14.0,
        max_z = 14.0,
        playable_min_x = -47.5,
        playable_max_x = -29.0,
        corridor_min_z = -13.5,
        corridor_max_z = 13.5,
        gate_pos = { x = -29.5, y = 0.0, z = 0.0 },
        entry_pos = { x = -32.5, y = 0.0, z = 0.0, yaw = -90.0 },
        spawn_pos = { x = -33.0, y = 0.0, z = 0.0, yaw = -90.0 },
        center = { x = -39.0, y = 0.0, z = 0.0 },
        points = { "outer_w_community", "outer_w_sales", "outer_w_home" },
        unlock_hint = "摊位升至Lv2、进入2018年，或2008–2011实业开局自动解锁",
    },
    east = {
        id = "east",
        zone_id = "east",
        name = "滨江创意园与跨境直播港",
        short_name = "滨江创意园",
        subtitle = "工业风厂房 · 直播发货仓 · 跨境出海路演港",
        min_x = 30.0,
        max_x = 48.0,
        min_z = -14.0,
        max_z = 14.0,
        playable_min_x = 29.0,
        playable_max_x = 47.5,
        corridor_min_z = -13.5,
        corridor_max_z = 13.5,
        gate_pos = { x = 29.5, y = 0.0, z = 1.5 },
        entry_pos = { x = 32.5, y = 0.0, z = 1.5, yaw = 90.0 },
        spawn_pos = { x = 33.0, y = 0.0, z = 1.5, yaw = 90.0 },
        center = { x = 39.0, y = 0.0, z = 0.0 },
        points = { "outer_e_studio", "outer_e_harbor" },
        unlock_hint = "租下创业孵化楼101，或进入2018年后自动解锁",
    },
    north = {
        id = "north",
        zone_id = "north",
        name = "星云金融广场与未来算力地标",
        short_name = "星云金融广场",
        subtitle = "深蓝金融大厦群 · 创投沙龙桌 · 青金未来算力塔",
        min_x = -18.0,
        max_x = 18.0,
        min_z = 30.0,
        max_z = 48.0,
        playable_min_z = 29.0,
        playable_max_z = 47.5,
        corridor_min_x = -17.5,
        corridor_max_x = 17.5,
        gate_pos = { x = 0.0, y = 0.0, z = 29.5 },
        entry_pos = { x = -9.5, y = 0.0, z = 32.5, yaw = 0.0 },
        spawn_pos = { x = 0.0, y = 0.0, z = 33.5, yaw = 0.0 },
        center = { x = 0.0, y = 0.0, z = 39.0 },
        points = { "outer_n_salon", "outer_n_ai_plaza" },
        unlock_hint = "进入2020年后，或完成融资/开启AI一人公司自动解锁",
    },
}

-- 五大功能分区定义（A 南门广场 / B 烟火夜市 / C 极光咖啡馆与孵化楼 / D 星云写字楼北轴 / E 中心十字路口）
M.ZONES = {
    A = {
        id = "A",
        name = "大学南门毕业广场",
        short_name = "毕业广场",
        min_x = -26.0,
        max_x = 26.0,
        min_z = -29.0,
        max_z = -10.0,
        center = { x = 0.0, y = 0.0, z = -19.5 },
    },
    B = {
        id = "B",
        name = "烟火夜市一条街",
        short_name = "烟火夜市",
        min_x = -29.0,
        max_x = -10.0,
        min_z = -10.0,
        max_z = 16.0,
        center = { x = -19.5, y = 0.0, z = 3.0 },
    },
    C = {
        id = "C",
        name = "极光咖啡馆与孵化楼",
        short_name = "创业街区",
        min_x = 10.0,
        max_x = 29.0,
        min_z = -10.0,
        max_z = 16.0,
        center = { x = 19.5, y = 0.0, z = 3.0 },
    },
    D = {
        id = "D",
        name = "星云写字楼与自习室",
        short_name = "写字楼北轴",
        min_x = -24.0,
        max_x = 24.0,
        min_z = 16.0,
        max_z = 29.0,
        center = { x = 0.0, y = 0.0, z = 22.5 },
    },
    E = {
        id = "E",
        name = "中心十字路口",
        short_name = "十字路口",
        min_x = -10.0,
        max_x = 10.0,
        min_z = -10.0,
        max_z = 10.0,
        center = { x = 0.0, y = 0.0, z = 0.0 },
    },
}

-- 玩家出生点：大学南门广场面向正北 (+Z)，拱门北侧 9.5m 开阔广场避免相机被横幅遮挡
M.PLAYER_SPAWN = {
    x = 0.0,
    y = 0.0,
    z = -17.5,
    yaw = 0.0,
    zone = "A",
}

-- 核心地标与交互点精确坐标表（全部为 { x, y, z, ... }）
M.POINTS = {
    -- A 区：大学南门毕业广场
    player_spawn = {
        id = "player_spawn",
        landmark_id = "LM_A2",
        name = "毕业广场出生点",
        x = 0.0,
        y = 0.0,
        z = -17.5,
        yaw = 0.0,
        zone = "A",
    },
    south_gate_arch = {
        id = "south_gate_arch",
        landmark_id = "LM_A1",
        name = "2015届毕业红砖拱门",
        x = 0.0,
        y = 0.0,
        z = -27.0,
        yaw = 0.0,
        size = { w = 10.0, d = 2.5, h = 6.5 },
        zone = "A",
    },
    luggage_west = {
        id = "luggage_west",
        landmark_id = "LM_A2_W",
        name = "毕业行李箱堆(西)",
        x = -3.5,
        y = 0.0,
        z = -22.5,
        yaw = 20.0,
        size = { w = 2.5, d = 2.0, h = 1.2 },
        zone = "A",
    },
    luggage_east = {
        id = "luggage_east",
        landmark_id = "LM_A2_E",
        name = "毕业行李箱堆(东)",
        x = 3.5,
        y = 0.0,
        z = -22.5,
        yaw = -15.0,
        size = { w = 2.5, d = 2.0, h = 1.2 },
        zone = "A",
    },
    laozhou_cart = {
        id = "laozhou_cart",
        landmark_id = "LM_A3",
        interact_id = "prop_laozhou_cart",
        name = "老周二手推车",
        x = -14.0,
        y = 0.0,
        z = -18.0,
        yaw = 45.0,
        radius = 2.4,
        size = { w = 5.0, d = 4.0, h = 2.0 },
        zone = "A",
    },
    laozhou_start_pos = {
        id = "laozhou_start_pos",
        name = "老周初始站位",
        x = -12.5,
        y = 0.0,
        z = -18.0,
        yaw = 115.0,
        zone = "A",
    },
    job_board = {
        id = "job_board",
        landmark_id = "LM_A4",
        name = "毕业生就业公告栏",
        x = 11.0,
        y = 0.0,
        z = -18.0,
        yaw = 0.0,
        size = { w = 4.0, d = 0.8, h = 2.8 },
        zone = "A",
    },
    monument = {
        id = "monument",
        landmark_id = "LM_A5",
        interact_id = "LM_A5_monument",
        name = "平行人生3D纪念碑",
        x = -9.5,
        y = 0.0,
        z = -12.5,
        yaw = 0.0,
        radius = 2.2,
        size = { w = 3.0, d = 3.0, h = 4.5 },
        zone = "A",
    },

    -- B 区：烟火夜市一条街
    laochen_booth = {
        id = "laochen_booth",
        landmark_id = "LM_B1",
        name = "老陈夜市网格岗亭",
        x = -11.5,
        y = 0.0,
        z = -7.0,
        yaw = -90.0,
        size = { w = 2.8, d = 2.8, h = 2.8 },
        zone = "B",
    },
    supply_point = {
        id = "supply_point",
        landmark_id = "LM_B2",
        interact_id = "LM_B2_supply",
        name = "食材补给批发点",
        x = -24.5,
        y = 0.0,
        z = -6.0,
        yaw = 90.0,
        radius = 2.4,
        size = { w = 5.0, d = 4.0, h = 2.6 },
        zone = "B",
    },
    stall_build_pad = {
        id = "stall_build_pad",
        landmark_id = "LM_B3",
        interact_id = "stall_pad_lv1",
        name = "主角烤冷面摊位建造点",
        x = -19.5,
        y = 0.0,
        z = 3.0,
        yaw = 90.0,
        radius = 2.0,
        size = { w = 6.0, d = 5.0, h = 3.8 },
        zone = "B",
    },
    stall_cook_ring = {
        id = "stall_cook_ring",
        interact_id = "stall_grill_01",
        name = "铁板烹饪互动圈",
        x = -17.8,
        y = 0.0,
        z = 3.0,
        yaw = 90.0,
        radius = 1.8,
        zone = "B",
    },
    stall_rain_awning = {
        id = "stall_rain_awning",
        interact_id = "stall_rain_switch",
        name = "防雨棚开关点",
        x = -19.5,
        y = 0.0,
        z = 5.2,
        yaw = 90.0,
        radius = 1.6,
        zone = "B",
    },
    stall_upgrade_pad = {
        id = "stall_upgrade_pad",
        interact_id = "stall_pad_lv2",
        name = "Lv2霓虹防雨棚升级圈",
        x = -19.5,
        y = 0.0,
        z = 0.2,
        yaw = 90.0,
        radius = 1.6,
        zone = "B",
    },
    stall_helper_pad = {
        id = "stall_helper_pad",
        interact_id = "stall_hire_helper",
        name = "兼职学弟帮工招募圈",
        x = -17.2,
        y = 0.0,
        z = 0.2,
        yaw = 90.0,
        radius = 1.5,
        zone = "B",
    },
    stall_helper_work_pos = {
        id = "stall_helper_work_pos",
        name = "兼职帮工站位",
        x = -18.6,
        y = 0.0,
        z = 4.1,
        yaw = 90.0,
        zone = "B",
    },
    meijie_stall = {
        id = "meijie_stall",
        landmark_id = "LM_B4",
        name = "梅姐炒粉摊",
        x = -19.5,
        y = 0.0,
        z = 10.5,
        yaw = 90.0,
        size = { w = 4.5, d = 3.5, h = 2.8 },
        zone = "B",
    },
    nightmarket_neon_wall = {
        id = "nightmarket_neon_wall",
        landmark_id = "LM_B5",
        name = "网红打卡灯光牌",
        x = -24.5,
        y = 0.0,
        z = 14.5,
        yaw = 135.0,
        size = { w = 4.5, d = 1.2, h = 3.4 },
        zone = "B",
    },
    laozhou_teahouse = {
        id = "laozhou_teahouse",
        landmark_id = "LM_B6",
        name = "老周夜市茶座",
        x = -12.0,
        y = 0.0,
        z = 14.0,
        yaw = 180.0,
        size = { w = 2.5, d = 2.5, h = 1.5 },
        zone = "B",
    },
    regret_lantern_corner = {
        id = "regret_lantern_corner",
        name = "深夜不打烊灯箱角",
        x = -12.0,
        y = 0.0,
        z = 12.0,
        yaw = -90.0,
        zone = "B",
    },

    -- C 区：极光咖啡馆与创业孵化楼 101
    aurora_cafe_patio = {
        id = "aurora_cafe_patio",
        landmark_id = "LM_C1_patio",
        interact_id = "LM_C1_patio",
        name = "极光咖啡馆露天座",
        x = 13.5,
        y = 0.0,
        z = -4.0,
        yaw = -90.0,
        radius = 2.5,
        zone = "C",
    },
    aurora_cafe_main = {
        id = "aurora_cafe_main",
        landmark_id = "LM_C1",
        name = "极光咖啡馆主体",
        x = 22.0,
        y = 0.0,
        z = -4.0,
        yaw = -90.0,
        size = { w = 10.0, d = 7.0, h = 4.2 },
        zone = "C",
    },
    investor_corner = {
        id = "investor_corner",
        landmark_id = "LM_C2",
        name = "投资人落地玻璃雅座",
        x = 22.6,
        y = 0.0,
        z = -8.5,
        yaw = -120.0,
        size = { w = 4.0, d = 3.5, h = 3.0 },
        zone = "C",
    },
    incubator_office = {
        id = "incubator_office",
        landmark_id = "LM_C3",
        name = "创业孵化楼101",
        x = 20.0,
        y = 0.0,
        z = 10.0,
        yaw = -90.0,
        size = { w = 14.0, d = 12.0, h = 2.4 },
        zone = "C",
    },
    office_entrance = {
        id = "office_entrance",
        name = "孵化楼101入口",
        x = 13.0,
        y = 0.0,
        z = 9.0,
        yaw = 90.0,
        zone = "C",
    },
    office_slot_1 = {
        id = "office_slot_1",
        interact_id = "office_pad_slot1",
        name = "孵化楼槽1·创始双屏工位",
        x = 16.0,
        y = 0.0,
        z = 7.5,
        yaw = 0.0,
        radius = 1.8,
        zone = "C",
    },
    office_slot_2 = {
        id = "office_slot_2",
        interact_id = "office_pad_slot2",
        name = "孵化楼槽2·白板与咖啡角",
        x = 23.5,
        y = 0.0,
        z = 7.5,
        yaw = 0.0,
        radius = 1.8,
        zone = "C",
    },
    office_slot_3 = {
        id = "office_slot_3",
        interact_id = "office_pad_slot3",
        name = "孵化楼槽3·服务器机柜",
        x = 16.0,
        y = 0.0,
        z = 13.0,
        yaw = 180.0,
        radius = 1.8,
        zone = "C",
    },
    office_slot_4 = {
        id = "office_slot_4",
        interact_id = "office_pad_ai_terminal",
        name = "孵化楼槽4·路演与AI终端",
        x = 23.5,
        y = 0.0,
        z = 13.0,
        yaw = 180.0,
        radius = 1.8,
        zone = "C",
    },

    -- D 区：星云写字楼北天际线与自习室
    study_room = {
        id = "study_room",
        landmark_id = "LM_D1",
        name = "考公自习室",
        x = -17.0,
        y = 0.0,
        z = 23.0,
        yaw = 180.0,
        size = { w = 9.0, d = 6.0, h = 4.0 },
        zone = "D",
    },
    nebula_tower = {
        id = "nebula_tower",
        landmark_id = "LM_D2",
        name = "星云科技写字楼",
        x = 0.0,
        y = 0.0,
        z = 24.0,
        yaw = 180.0,
        size = { w = 12.0, d = 8.0, h = 14.0 },
        zone = "D",
    },
    nebula_gate = {
        id = "nebula_gate",
        name = "星云科技打卡闸机",
        x = 0.0,
        y = 0.0,
        z = 19.0,
        yaw = 180.0,
        zone = "D",
    },
    recruit_booth = {
        id = "recruit_booth",
        landmark_id = "LM_D3",
        name = "人才招聘亭",
        x = 11.0,
        y = 0.0,
        z = 19.5,
        yaw = 180.0,
        size = { w = 3.5, d = 2.5, h = 2.8 },
        zone = "D",
    },
    realty_shop = {
        id = "realty_shop",
        landmark_id = "LM_D4",
        name = "安居房产中介",
        x = 19.0,
        y = 0.0,
        z = 23.5,
        yaw = 180.0,
        size = { w = 7.0, d = 5.0, h = 3.8 },
        zone = "D",
    },

    -- E 区：中心十字路口与公交站
    crossroads = {
        id = "crossroads",
        landmark_id = "LM_E1",
        name = "中心十字路口",
        x = 0.0,
        y = 0.0,
        z = 0.0,
        yaw = 0.0,
        road_width = 7.0,
        zone = "E",
    },
    bus_stop_west = {
        id = "bus_stop_west",
        landmark_id = "LM_E2_W",
        name = "西侧公交站台",
        x = -6.5,
        y = 0.0,
        z = -6.5,
        yaw = 0.0,
        size = { w = 4.5, d = 1.8, h = 2.8 },
        zone = "E",
    },
    bus_stop_east = {
        id = "bus_stop_east",
        landmark_id = "LM_E2_E",
        name = "东侧公交站台",
        x = 6.5,
        y = 0.0,
        z = -6.5,
        yaw = 0.0,
        size = { w = 4.5, d = 1.8, h = 2.8 },
        zone = "E",
    },
    era_led_screen = {
        id = "era_led_screen",
        landmark_id = "LM_E3",
        name = "时代广告LED大屏",
        x = 7.0,
        y = 0.0,
        z = 7.0,
        yaw = -135.0,
        size = { w = 4.5, d = 1.0, h = 7.5 },
        zone = "E",
    },
    era_stage_nw = {
        id = "era_stage_nw",
        landmark_id = "LM_E4_NW",
        name = "路口西北年代舞台",
        x = -7.0,
        y = 0.0,
        z = 7.0,
        yaw = 135.0,
        size = { w = 5.0, d = 5.0, h = 0.2 },
        zone = "E",
    },
    era_stage_se = {
        id = "era_stage_se",
        landmark_id = "LM_E4_SE",
        name = "路口东南年代舞台",
        x = 7.0,
        y = 0.0,
        z = -8.5,
        yaw = -45.0,
        size = { w = 5.0, d = 5.0, h = 0.2 },
        zone = "E",
    },
    fast_travel_hub = {
        id = "fast_travel_hub",
        landmark_id = "LM_E5",
        interact_id = "fast_travel_hub",
        name = "中心十字路口快捷通勤站牌",
        x = 4.5,
        y = 0.0,
        z = -4.5,
        yaw = -45.0,
        radius = 2.0,
        size = { w = 1.2, d = 0.6, h = 2.8 },
        zone = "E",
    },

    -- 4 大篇章专属 3D 实操互动台（严格位于非阻塞侧位，仅在对应年代激活）
    era_station_2018 = {
        id = "era_station_2018",
        interact_id = "era_station_2018",
        name = "2018网红直播爆单台",
        x = -6.4,
        y = 0.0,
        z = -20.5,
        yaw = 25.0,
        radius = 2.3,
        size = { w = 1.8, d = 1.0, h = 2.1 },
        zone = "A",
    },
    era_station_2020 = {
        id = "era_station_2020",
        interact_id = "era_station_2020",
        name = "2020蓝棚社区保供打包台",
        x = 7.2,
        y = 0.0,
        z = -13.6,
        yaw = -35.0,
        radius = 2.3,
        size = { w = 2.0, d = 1.0, h = 1.6 },
        zone = "A",
    },
    era_station_2023 = {
        id = "era_station_2023",
        interact_id = "era_station_2023",
        name = "2023灵犀AI智能体排单终端",
        x = 6.2,
        y = 0.0,
        z = -12.6,
        yaw = -30.0,
        radius = 2.3,
        size = { w = 1.8, d = 1.0, h = 1.9 },
        zone = "A",
    },
    era_station_2030 = {
        id = "era_station_2030",
        interact_id = "era_station_2030",
        name = "2030玻璃纪念角时光明信片台",
        x = 5.4,
        y = 0.0,
        z = -20.2,
        yaw = -26.0,
        radius = 2.3,
        size = { w = 1.2, d = 0.9, h = 1.8 },
        zone = "A",
    },

    -- 外扩西区（x -48..-30, z -14..14）：老城居民社区 & 售楼中心
    outer_w_community = {
        id = "outer_w_community",
        landmark_id = "LM_W1",
        interact_id = "outer_w_community",
        name = "社区团购保供驿站",
        district = "west",
        x = -37.0,
        y = 0.0,
        z = -4.0,
        yaw = 90.0,
        radius = 2.4,
        size = { w = 4.6, d = 3.2, h = 2.8 },
        zone = "west",
    },
    outer_w_sales = {
        id = "outer_w_sales",
        landmark_id = "LM_W2",
        interact_id = "outer_w_sales",
        name = "城市售楼中心",
        district = "west",
        x = -39.0,
        y = 0.0,
        z = 7.5,
        yaw = 180.0,
        radius = 2.6,
        size = { w = 8.0, d = 5.6, h = 4.4 },
        zone = "west",
    },
    outer_w_home = {
        id = "outer_w_home",
        landmark_id = "LM_W3",
        interact_id = "outer_w_home",
        name = "老城安居落脚处",
        district = "west",
        x = -44.0,
        y = 0.0,
        z = -8.5,
        yaw = 90.0,
        radius = 2.4,
        size = { w = 5.6, d = 5.0, h = 7.8 },
        zone = "west",
    },

    -- 外扩东区（x 30..48, z -14..14）：滨江创意园 & 跨境直播港
    outer_e_studio = {
        id = "outer_e_studio",
        landmark_id = "LM_E_OUT1",
        interact_id = "outer_e_studio",
        name = "直播电商与实体发货仓",
        district = "east",
        x = 37.5,
        y = 0.0,
        z = 5.5,
        yaw = -90.0,
        radius = 2.6,
        size = { w = 8.2, d = 5.6, h = 4.8 },
        zone = "east",
    },
    outer_e_harbor = {
        id = "outer_e_harbor",
        landmark_id = "LM_E_OUT2",
        interact_id = "outer_e_harbor",
        name = "陆志远跨境出海路演港",
        district = "east",
        x = 43.5,
        y = 0.0,
        z = -6.0,
        yaw = -90.0,
        radius = 2.6,
        size = { w = 7.0, d = 5.0, h = 3.8 },
        zone = "east",
    },

    -- 外扩北区（x -18..18, z 30..48）：星云金融广场 & 未来算力地标
    outer_n_salon = {
        id = "outer_n_salon",
        landmark_id = "LM_N1",
        interact_id = "outer_n_salon",
        name = "创投沙龙谈判桌",
        district = "north",
        x = -7.5,
        y = 0.0,
        z = 38.5,
        yaw = 180.0,
        radius = 2.5,
        size = { w = 5.0, d = 5.0, h = 2.4 },
        zone = "north",
    },
    outer_n_ai_plaza = {
        id = "outer_n_ai_plaza",
        landmark_id = "LM_N2",
        interact_id = "outer_n_ai_plaza",
        name = "未来算力与发布广场",
        district = "north",
        x = 8.0,
        y = 0.0,
        z = 41.0,
        yaw = 180.0,
        radius = 2.8,
        size = { w = 6.5, d = 6.5, h = 10.5 },
        zone = "north",
    },
}

-- 孵化楼 101 四个室内建造槽位
M.OFFICE_SLOTS = {
    {
        index = 1,
        id = "office_pad_slot1",
        name = "创始双屏工位",
        cost = 8000,
        pos = { x = 16.0, y = 0.0, z = 7.5 },
        prop_name = "Office_Slot1_Desk",
    },
    {
        index = 2,
        id = "office_pad_slot2",
        name = "白板与咖啡角",
        cost = 3000,
        pos = { x = 23.5, y = 0.0, z = 7.5 },
        prop_name = "Office_Slot2_Board",
    },
    {
        index = 3,
        id = "office_pad_slot3",
        name = "服务器机柜",
        cost = 20000,
        pos = { x = 16.0, y = 0.0, z = 13.0 },
        prop_name = "Office_Slot3_Server",
    },
    {
        index = 4,
        id = "office_pad_ai_terminal",
        name = "路演与AI算力终端",
        cost = 50000,
        pos = { x = 23.5, y = 0.0, z = 13.0 },
        prop_name = "Office_Slot4_AITerminal",
    },
}

-- 烤冷面摊前 5 个顾客排队槽位（起始 (-15, 0, 3)，沿 -Z 间隔 1.2m 防穿模，面朝 -X）
M.QUEUE_SLOTS = {
    { index = 1, x = -15.0, y = 0.0, z = 3.0, yaw = -90.0 },
    { index = 2, x = -15.0, y = 0.0, z = 1.8, yaw = -90.0 },
    { index = 3, x = -15.0, y = 0.0, z = 0.6, yaw = -90.0 },
    { index = 4, x = -15.0, y = 0.0, z = -0.6, yaw = -90.0 },
    { index = 5, x = -15.0, y = 0.0, z = -1.8, yaw = -90.0 },
}

-- SQ_01 老陈合规支线：摊位周边 3 处散落纸袋坐标
M.TRASH_SPOTS_SQ01 = {
    { id = "trash_sq01_1", x = -16.0, y = 0.0, z = 5.0 },
    { id = "trash_sq01_2", x = -14.0, y = 0.0, z = 1.0 },
    { id = "trash_sq01_3", x = -16.0, y = 0.0, z = -2.0 },
}

-- 7 盏无影街灯点光源（严格独立挂载于 Scene/StreetLights，绝不放进 LightGroup）
M.STREET_LIGHTS = {
    {
        id = "light_south_gate",
        name = "大学南门拱门暖光",
        pos = { x = 0.0, y = 4.5, z = -26.0 },
        color = { r = 1.00, g = 0.82, b = 0.55 },
        range = 14.0,
        brightness = 2.2,
        zone = "A",
    },
    {
        id = "light_player_stall",
        name = "主角摊位炭火主光",
        pos = { x = -18.5, y = 3.2, z = 3.0 },
        color = { r = 1.00, g = 0.62, b = 0.28 },
        range = 13.0,
        brightness = 2.8,
        zone = "B",
    },
    {
        id = "light_meijie_stall",
        name = "梅姐炒粉摊暖光",
        pos = { x = -18.5, y = 3.2, z = 11.0 },
        color = { r = 1.00, g = 0.55, b = 0.25 },
        range = 10.0,
        brightness = 2.2,
        zone = "B",
    },
    {
        id = "light_aurora_cafe",
        name = "极光咖啡馆露天暖黄光",
        pos = { x = 16.0, y = 3.5, z = -4.0 },
        color = { r = 1.00, g = 0.78, b = 0.45 },
        range = 12.0,
        brightness = 2.3,
        zone = "C",
    },
    {
        id = "light_incubator_office",
        name = "创业孵化办公室冷白光",
        pos = { x = 20.0, y = 3.8, z = 10.0 },
        color = { r = 0.68, g = 0.86, b = 1.00 },
        alert_color = { r = 1.00, g = 0.25, b = 0.20 },
        range = 14.0,
        brightness = 2.4,
        zone = "C",
    },
    {
        id = "light_crossroads_led",
        name = "十字路口时代大屏溢光",
        pos = { x = 5.5, y = 4.5, z = 5.5 },
        color = { r = 0.91, g = 0.36, b = 0.29 },
        range = 14.0,
        brightness = 2.0,
        era_color_driven = true,
        zone = "E",
    },
    {
        id = "light_nebula_north",
        name = "星云写字楼北轴光",
        pos = { x = 0.0, y = 5.5, z = 21.0 },
        color = { r = 0.75, g = 0.88, b = 1.00 },
        range = 16.0,
        brightness = 2.0,
        zone = "D",
    },
}

-- 顾客人行道刷出、进队与离场路点表（Phase 1 零 NavMesh 稳定转向）
M.CUSTOMER_WAYPOINTS = {
    spawns = {
        { id = "spawn_bus_west", x = -6.5, y = 0.0, z = -6.5 },
        { id = "spawn_bus_east", x = 6.5, y = 0.0, z = -6.5 },
        { id = "spawn_west_road", x = -27.5, y = 0.0, z = 0.0 },
        { id = "spawn_north_axis", x = 0.0, y = 0.0, z = 18.0 },
    },
    to_stall_routes = {
        -- 从西侧公交站进夜市排队
        {
            { x = -6.5, y = 0.0, z = -6.5 },
            { x = -9.0, y = 0.0, z = -3.5 },
            { x = -13.5, y = 0.0, z = -2.5 },
            { x = -15.0, y = 0.0, z = -1.8 },
        },
        -- 从东侧公交站穿十字路口进夜市
        {
            { x = 6.5, y = 0.0, z = -6.5 },
            { x = 0.0, y = 0.0, z = -4.5 },
            { x = -11.0, y = 0.0, z = -3.5 },
            { x = -15.0, y = 0.0, z = -1.8 },
        },
        -- 从北侧写字楼下班走来夜市
        {
            { x = 0.0, y = 0.0, z = 18.0 },
            { x = -5.5, y = 0.0, z = 10.0 },
            { x = -13.5, y = 0.0, z = 6.5 },
            { x = -15.0, y = 0.0, z = 3.0 },
        },
    },
    exit_routes = {
        -- 取餐后沿夜市北口散步离场
        {
            { x = -13.0, y = 0.0, z = 5.5 },
            { x = -12.5, y = 0.0, z = 15.0 },
            { x = -6.0, y = 0.0, z = 18.5 },
        },
        -- 取餐后回西侧公交站离场
        {
            { x = -12.5, y = 0.0, z = 0.0 },
            { x = -9.0, y = 0.0, z = -5.0 },
            { x = -6.5, y = 0.0, z = -6.5 },
        },
    },
}

-- 5 处「当年遗憾」永久 3D 纪念物挂点
M.REGRET_MONUMENTS = {
    REGRET_01 = { x = -7.5, y = 0.0, z = -14.5, prop_name = "Monument_Regret_GoldenCart" },
    REGRET_02 = { x = -11.5, y = 0.0, z = -14.5, prop_name = "Monument_Regret_NapkinBP" },
    REGRET_03 = { x = -7.5, y = 0.0, z = -11.0, prop_name = "Monument_Regret_RainLamp" },
    REGRET_04 = { x = -11.5, y = 0.0, z = -11.0, prop_name = "Monument_Regret_RestartStone" },
    REGRET_05 = { x = -12.0, y = 0.0, z = 12.0, prop_name = "Monument_Regret_NightLantern" },
}

-- 6 大篇章独立 3D 环境视觉主题与实拍展示机位表（2015 / 2018 / 2020 / 2023 / 2030 / 2035）
-- 严格复用既有核心地标与交互锚点，确保 Bot 寻路与所有主线零回归
M.CHAPTER_ENVIRONMENTS = {
    [2015] = {
        year = 2015,
        id = "chapter_2015_campus_nightmarket",
        name = "大学城南门烟火夜市",
        subtitle = "红砖校门 · 梧桐串灯 · 炭火烟火气",
        default_hour = 20.2,
        default_weather = "clear",
        showcase_cam_pos = { x = 6.2, y = 4.6, z = -11.2 },
        showcase_cam_look = { x = -1.2, y = 2.2, z = -25.8 },
        showcase_fov = 50.0,
        player_spot = { x = 0.4, z = -18.5, yaw = 172.0 },
        featured_npcs = {
            { id = "lao_zhou", x = -3.4, z = -20.2, yaw = 135.0 },
            { id = "su_nian", x = 3.2, z = -19.8, yaw = -145.0 },
            { id = "zhou_zijie", x = -6.2, z = -17.6, yaw = 90.0 },
        },
    },
    [2018] = {
        year = 2018,
        id = "chapter_2018_neon_commercial",
        name = "繁华霓虹网红商业步行街",
        subtitle = "双柱霓虹门楼 · 巨型广告灯柱 · 网红玻璃快闪店",
        default_hour = 20.6,
        default_weather = "clear",
        showcase_cam_pos = { x = 6.8, y = 4.9, z = -10.5 },
        showcase_cam_look = { x = -0.5, y = 2.6, z = -26.2 },
        showcase_fov = 52.0,
        player_spot = { x = 0.6, z = -18.2, yaw = 175.0 },
        featured_npcs = {
            { id = "a_qi", x = -3.0, z = -19.5, yaw = 140.0 },
            { id = "zhou_zijie", x = 3.5, z = -19.0, yaw = -145.0 },
            { id = "gu_mingchuan", x = -5.8, z = -17.0, yaw = 95.0 },
        },
    },
    [2020] = {
        year = 2020,
        id = "chapter_2020_rainy_supply_corner",
        name = "细雨老小区保供街角",
        subtitle = "灰白旧楼零星暖窗 · 蓝色保供帐篷 · 湿润反光沥青",
        default_hour = 21.0,
        default_weather = "rain",
        showcase_cam_pos = { x = 5.4, y = 4.4, z = -11.0 },
        showcase_cam_look = { x = -1.6, y = 2.1, z = -25.2 },
        showcase_fov = 52.0,
        player_spot = { x = 0.5, z = -18.0, yaw = 170.0 },
        featured_npcs = {
            { id = "lao_chen", x = -3.4, z = -20.0, yaw = 140.0 },
            { id = "su_nian", x = 3.4, z = -19.4, yaw = -140.0 },
            { id = "lu_zhiyuan", x = -6.0, z = -17.2, yaw = 110.0 },
        },
    },
    [2023] = {
        year = 2023,
        id = "chapter_2023_tech_park_atrium",
        name = "科技园玻璃幕墙算力中庭",
        subtitle = "玻璃幕墙写字楼 · 冰青全息算力矩阵 · 空中连廊",
        default_hour = 19.4,
        default_weather = "clear",
        showcase_cam_pos = { x = 7.4, y = 5.0, z = -10.2 },
        showcase_cam_look = { x = -0.6, y = 2.8, z = -26.0 },
        showcase_fov = 52.0,
        player_spot = { x = 0.4, z = -18.2, yaw = 175.0 },
        featured_npcs = {
            { id = "zhou_zijie", x = -3.2, z = -19.6, yaw = 135.0 },
            { id = "chen_xiaoman", x = 3.4, z = -19.2, yaw = -140.0 },
            { id = "gu_mingchuan", x = -5.6, z = -16.8, yaw = 100.0 },
        },
    },
    [2030] = {
        year = 2030,
        id = "chapter_2030_future_eco_corridor",
        name = "近未来智慧生态连廊",
        subtitle = "浅色流线建筑 · 垂直绿植柱 · 低空无人机航道 · 玻璃护栏2015纪念角",
        default_hour = 17.8,
        default_weather = "clear",
        showcase_cam_pos = { x = 5.6, y = 4.8, z = -11.2 },
        showcase_cam_look = { x = 1.4, y = 2.5, z = -24.5 },
        showcase_fov = 55.0,
        player_spot = { x = 1.0, z = -18.4, yaw = 165.0 },
        featured_npcs = {
            { id = "su_nian", x = -2.2, z = -19.8, yaw = 132.0 },
            { id = "zhou_zijie", x = 3.4, z = -19.0, yaw = -138.0 },
            { id = "lu_zhiyuan", x = -5.6, z = -17.4, yaw = 98.0 },
        },
    },
    [2035] = {
        year = 2035,
        id = "chapter_2035_sunrise_memorial_park",
        name = "晨曦南门纪念公园",
        subtitle = "红砖老南门重逢 · 金色秋日银杏林荫 · 白色大理石时光广场",
        default_hour = 7.4,
        default_weather = "clear",
        showcase_cam_pos = { x = 4.6, y = 4.6, z = -11.0 },
        showcase_cam_look = { x = -1.2, y = 2.4, z = -25.2 },
        showcase_fov = 53.0,
        player_spot = { x = 0.2, z = -18.4, yaw = 175.0 },
        featured_npcs = {
            { id = "su_nian", x = -2.8, z = -19.8, yaw = 138.0 },
            { id = "lao_zhou", x = 3.2, z = -19.6, yaw = -142.0 },
            { id = "zhou_zijie", x = -5.6, z = -17.5, yaw = 100.0 },
        },
    },
}

--- 将任意年份映射到 6 大独立篇章槽位 (2015 / 2018 / 2020 / 2023 / 2030 / 2035)
---@param year integer|nil
---@return integer bucketYear
function M.GetChapterBucket(year)
    local y = math.floor(tonumber(year) or 2015)
    if y >= 2035 then
        return 2035
    elseif y >= 2030 then
        return 2030
    elseif y >= 2023 then
        return 2023
    elseif y >= 2020 then
        return 2020
    elseif y >= 2018 then
        return 2018
    end
    return 2015
end

--- 获取指定年份对应的篇章环境配置
---@param year integer|nil
---@return table
function M.GetChapterEnvironment(year)
    local bucket = M.GetChapterBucket(year)
    return M.CHAPTER_ENVIRONMENTS[bucket] or M.CHAPTER_ENVIRONMENTS[2015]
end

---根据水平坐标 (x, z) 判定当前所属分区 ID ("A"|"B"|"C"|"D"|"E"|"west"|"east"|"north")
---核心内环 [-30..30] 判定逻辑与原版 100% 保持一致
---@param x number
---@param z number
---@return string zoneId
function M.GetZoneAt(x, z)
    local px = tonumber(x) or 0.0
    local pz = tonumber(z) or 0.0
    if px < -30.0 then
        return "west"
    elseif px > 30.0 then
        return "east"
    elseif pz > 30.0 then
        return "north"
    end
    if pz < -10.0 then
        return "A"
    elseif pz > 16.0 then
        return "D"
    elseif px < -10.0 then
        return "B"
    elseif px > 10.0 then
        return "C"
    else
        return "E"
    end
end

---获取分区中文名（兼容核心 5 区与 3 个外扩街区）
---@param zoneId string
---@return string
function M.GetZoneName(zoneId)
    local z = M.ZONES[zoneId]
    if z then
        return z.name
    end
    local outer = M.GetOuterDistrictInfo(zoneId)
    if outer then
        return outer.name
    end
    return "毕业街区"
end

---获取指定外扩街区配置 ("west"|"east"|"north")
---@param key string|nil
---@return table|nil
function M.GetOuterDistrictInfo(key)
    if type(key) ~= "string" then
        return nil
    end
    local k = string.lower(key)
    if k == "w" or k == "west" then
        return M.OUTER_DISTRICTS.west
    elseif k == "e_outer" or k == "east" then
        return M.OUTER_DISTRICTS.east
    elseif k == "n" or k == "north" then
        return M.OUTER_DISTRICTS.north
    end
    return M.OUTER_DISTRICTS[key]
end

---判定坐标是否位于某个外扩街区，若在核心区返回 nil
---@param x number
---@param z number
---@return string|nil districtKey
function M.GetOuterDistrictAt(x, z)
    local px = tonumber(x) or 0.0
    local pz = tonumber(z) or 0.0
    if px < -30.0 then
        return "west"
    elseif px > 30.0 then
        return "east"
    elseif pz > 30.0 then
        return "north"
    end
    return nil
end

---按 ID 获取精确地标点
---@param pointId string
---@return table|nil
function M.GetPoint(pointId)
    return M.POINTS[pointId]
end

return M
