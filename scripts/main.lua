-- ============================================================================
-- 人江湖 - 放置挂机养成游戏
-- 竖屏文字UI形式，对标洛奇核心（无职业、熟练度进阶、悟性稀缺取舍）
-- ============================================================================

local UI = require("urhox-libs/UI")

-- ============================================================================
-- 游戏配置
-- ============================================================================
local CONFIG = {
    Title = "人江湖",
    -- 挂机时间倍率（调试用，1.0为正常速度）
    TimeScale = 60.0,  -- 1秒 = 1分钟游戏时间，方便测试
    -- 基础挂机间隔（游戏内秒数）
    IdleTickInterval = 3600,  -- 1小时判定一次
    -- 随机事件间隔
    EventInterval = 3600 * 4,  -- 4小时刷新一次
    -- 生存消耗
    HungerPerTick = 5,
    StaminaPerTick = 3,
}

-- ============================================================================
-- 技能定义
-- ============================================================================
local SKILL_RANKS = { "初学", "入门", "熟练", "精通", "大成" }
local RANK_EXP_REQUIRED = { 100, 300, 600, 1200, 9999 }  -- 每段位升阶所需熟练度
local RANK_WISDOM_COST = { 0, 1, 2, 4, 8 }  -- 升阶消耗悟性

local SKILLS = {
    -- 防身武学
    { id = "fist", name = "拳脚", category = "martial", desc = "街头搏斗基础" },
    { id = "blade", name = "短刃", category = "martial", desc = "防身利器" },
    { id = "staff", name = "棍法", category = "martial", desc = "长兵器之首" },
    { id = "block", name = "格挡", category = "martial", desc = "以守为攻" },
    { id = "dodge", name = "闪避", category = "martial", desc = "身法灵巧" },
    { id = "brawl", name = "缠斗", category = "martial", desc = "市井混战" },
    -- 谋生手艺
    { id = "forge", name = "打铁", category = "craft", desc = "百炼成钢" },
    { id = "herb", name = "采药行医", category = "craft", desc = "悬壶济世" },
    { id = "farm", name = "耕作", category = "craft", desc = "稼穑之道" },
    { id = "cook", name = "炊事", category = "craft", desc = "柴米油盐" },
    { id = "travel", name = "赶路脚力", category = "craft", desc = "走南闯北" },
    { id = "repair", name = "修补", category = "craft", desc = "缝缝补补" },
}

-- 技能id -> 定义的映射
local SKILL_MAP = {}
for _, s in ipairs(SKILLS) do
    SKILL_MAP[s.id] = s
end

-- ============================================================================
-- 随机事件定义
-- ============================================================================
local MARTIAL_EVENTS = {
    { weight = 30, name = "偶遇路人切磋", desc = "路边一壮汉拦路比划，拳来脚往好不热闹。", skills = {"fist", "block"}, expBonus = 15 },
    { weight = 15, name = "撞见山贼拦路", desc = "三五蟊贼挡住去路，不得不亮家伙。", skills = {"blade", "staff"}, expBonus = 25, silverLoss = 5 },
    { weight = 8, name = "旁观武师打桩", desc = "远远瞧见一武师在院中练功，偷师片刻。", skills = {"fist", "dodge"}, expBonus = 35 },
    { weight = 5, name = "遭遇江湖仇杀", desc = "无辜卷入江湖纷争，仓皇应对。", skills = {"dodge", "brawl"}, expBonus = 40, wisdomChance = 0.1 },
}

local CRAFT_EVENTS = {
    { weight = 35, name = "路人上门求活", desc = "有人登门求药/打铁，赚得辛苦钱。", skills = {"forge", "herb"}, expBonus = 15, silverGain = 10 },
    { weight = 12, name = "材料意外丰收", desc = "今日运气不错，地里多收了不少。", skills = {"farm", "herb"}, expBonus = 20 },
    { weight = 10, name = "失手弄坏器物", desc = "手一滑砸坏了东西，亏了几分，倒学会了修补。", skills = {"repair"}, expBonus = 10, expLoss = 5 },
    { weight = 8, name = "富商高价收购", desc = "过路商人看中了手艺，出了好价钱。", skills = {"forge", "cook"}, silverGain = 30, wisdomChance = 0.05 },
}

-- ============================================================================
-- 游戏状态
-- ============================================================================
---@class GameState
local gameState = {
    -- 角色信息
    name = "无名氏",
    age = 16,
    rebirthCount = 0,
    
    -- 资源
    silver = 20,  -- 银两
    wisdom = 5,   -- 悟性
    food = 80,    -- 干粮
    
    -- 生存值 (0-100)
    hunger = 100,   -- 饱食度
    stamina = 100,  -- 体力值
    
    -- 技能状态 { exp=当前熟练度, rank=段位索引(1-5), training=修炼条目进度 }
    skills = {},
    
    -- 挂机状态
    idleSlots = {},  -- 当前挂机槽位 { skillId, startTime }
    maxIdleSlots = 2,  -- 最多同时挂机数
    
    -- 时间系统
    gameTime = 0,  -- 游戏内累计秒数
    lastTickTime = 0,
    lastEventTime = 0,
    
    -- 事件日志
    eventLog = {},
    maxLogSize = 50,
    
    -- 隐性保底计数器
    noLuckCounter = 0,
}

-- 初始化技能状态
for _, skill in ipairs(SKILLS) do
    gameState.skills[skill.id] = {
        exp = 0,
        rank = 1,
        training = 0,  -- 修炼条目进度 (0-100)
    }
end

-- 默认挂机槽位
gameState.idleSlots = {
    { skillId = "fist", active = true },
    { skillId = "farm", active = true },
}

-- ============================================================================
-- 核心逻辑：概率引擎
-- ============================================================================

--- 第一层：单次挂机基础随机加成
local function RollIdleTick(skillId)
    local skillState = gameState.skills[skillId]
    if not skillState then return 0, "" end
    
    local baseExp = 10
    local roll = math.random(100)
    
    -- 重历加成
    local bonusLuck = gameState.rebirthCount * 1  -- 每次重历+1%
    -- 高段位加成
    local rankBonus = 0
    if skillState.rank >= 5 then rankBonus = 10 end  -- 大成阶段概率翻倍部分
    
    local resultExp = baseExp
    local resultText = ""
    
    -- 保底机制
    if gameState.noLuckCounter >= 8 then
        roll = 1  -- 强制豁然开窍
        gameState.noLuckCounter = 0
    end
    
    if roll <= (2 + bonusLuck + rankBonus) then
        -- 豁然开窍 (2%)
        resultExp = baseExp * 3
        local wisdomGain = 1
        gameState.wisdom = gameState.wisdom + wisdomGain
        skillState.training = math.min(100, skillState.training + 15)
        resultText = "【豁然开窍】" .. SKILL_MAP[skillId].name .. "突然想通了关键一步！悟性+1"
        gameState.noLuckCounter = 0
    elseif roll <= (10 + bonusLuck + rankBonus) then
        -- 灵光一闪 (8%)
        resultExp = baseExp * 2
        skillState.training = math.min(100, skillState.training + 5)
        resultText = "【灵光一闪】" .. SKILL_MAP[skillId].name .. "练着练着有了新体会。"
        gameState.noLuckCounter = 0
    elseif roll <= (30 + bonusLuck) then
        -- 小有心得 (20%)
        resultExp = math.floor(baseExp * 1.5)
        resultText = "【小有心得】" .. SKILL_MAP[skillId].name .. "今日手感不错。"
        gameState.noLuckCounter = 0
    else
        -- 普通 (70%)
        resultExp = baseExp
        resultText = ""
        gameState.noLuckCounter = gameState.noLuckCounter + 1
    end
    
    -- 饥饿/疲劳惩罚
    if gameState.hunger <= 0 or gameState.stamina <= 0 then
        resultExp = math.floor(resultExp * 0.3)
        if resultText ~= "" then
            resultText = resultText .. "（体力不支，收效甚微）"
        end
    end
    
    -- 累加经验
    skillState.exp = skillState.exp + resultExp
    
    -- 检查是否可升阶
    CheckRankUp(skillId)
    
    return resultExp, resultText
end

--- 检查技能升阶
function CheckRankUp(skillId)
    local skillState = gameState.skills[skillId]
    local rank = skillState.rank
    if rank >= 5 then return end  -- 已大成
    
    local required = RANK_EXP_REQUIRED[rank]
    if skillState.exp >= required and skillState.training >= 100 then
        -- 检查悟性
        local cost = RANK_WISDOM_COST[rank + 1]
        if gameState.wisdom >= cost then
            -- 自动升阶
            gameState.wisdom = gameState.wisdom - cost
            skillState.rank = rank + 1
            skillState.exp = 0
            skillState.training = 0
            local msg = "【突破】" .. SKILL_MAP[skillId].name .. "晋升至「" .. SKILL_RANKS[rank + 1] .. "」！消耗悟性" .. cost
            AddLog(msg)
        end
    end
end

--- 第二层：随机事件触发
local function RollRandomEvent()
    -- 根据当前挂机技能类型决定事件池
    local hasMartial = false
    local hasCraft = false
    for _, slot in ipairs(gameState.idleSlots) do
        if slot.active and slot.skillId then
            local def = SKILL_MAP[slot.skillId]
            if def then
                if def.category == "martial" then hasMartial = true end
                if def.category == "craft" then hasCraft = true end
            end
        end
    end
    
    local eventPool = {}
    if hasMartial then
        for _, e in ipairs(MARTIAL_EVENTS) do
            table.insert(eventPool, e)
        end
    end
    if hasCraft then
        for _, e in ipairs(CRAFT_EVENTS) do
            table.insert(eventPool, e)
        end
    end
    
    if #eventPool == 0 then return end
    
    -- 加权随机选取
    local totalWeight = 0
    for _, e in ipairs(eventPool) do totalWeight = totalWeight + e.weight end
    
    local roll = math.random(totalWeight)
    local cumulative = 0
    local chosen = eventPool[1]
    for _, e in ipairs(eventPool) do
        cumulative = cumulative + e.weight
        if roll <= cumulative then
            chosen = e
            break
        end
    end
    
    -- 应用事件效果
    local logText = "▶ " .. chosen.name .. "：" .. chosen.desc
    
    if chosen.expBonus then
        for _, sid in ipairs(chosen.skills) do
            local ss = gameState.skills[sid]
            if ss then
                ss.exp = ss.exp + chosen.expBonus
                ss.training = math.min(100, ss.training + 3)
            end
        end
    end
    
    if chosen.silverGain then
        gameState.silver = gameState.silver + chosen.silverGain
        logText = logText .. " 银两+" .. chosen.silverGain
    end
    
    if chosen.silverLoss then
        gameState.silver = math.max(0, gameState.silver - chosen.silverLoss)
        logText = logText .. " 银两-" .. chosen.silverLoss
    end
    
    if chosen.expLoss then
        -- 小幅扣除第一个相关技能
        local sid = chosen.skills[1]
        if sid and gameState.skills[sid] then
            gameState.skills[sid].exp = math.max(0, gameState.skills[sid].exp - chosen.expLoss)
        end
    end
    
    if chosen.wisdomChance and math.random() < chosen.wisdomChance then
        gameState.wisdom = gameState.wisdom + 1
        logText = logText .. " 悟性+1"
    end
    
    AddLog(logText)
end

--- 生存值消耗
local function UpdateSurvival()
    gameState.hunger = math.max(0, gameState.hunger - CONFIG.HungerPerTick)
    gameState.stamina = math.max(0, gameState.stamina - CONFIG.StaminaPerTick)
    
    -- 炊事/耕作挂机可恢复食物
    for _, slot in ipairs(gameState.idleSlots) do
        if slot.active then
            if slot.skillId == "cook" then
                local gain = math.random(5, 15)
                gameState.food = gameState.food + gain
            elseif slot.skillId == "farm" then
                local gain = math.random(3, 8)
                gameState.food = gameState.food + gain
            end
        end
    end
    
    -- 如果有食物，自动补充饱食度
    if gameState.hunger < 50 and gameState.food > 0 then
        local eat = math.min(gameState.food, 30)
        gameState.food = gameState.food - eat
        gameState.hunger = math.min(100, gameState.hunger + eat)
        AddLog("肚子饿了，吃了些干粮。饱食度恢复。")
    end
    
    -- 体力自动恢复（休息）
    if gameState.stamina < 30 then
        gameState.stamina = math.min(100, gameState.stamina + 15)
        AddLog("歇息片刻，恢复些体力。")
    end
    
    -- 过度劳累
    if gameState.hunger <= 0 and gameState.stamina <= 0 then
        if math.random(100) <= 10 then
            -- 随机扣一点熟练度
            for _, slot in ipairs(gameState.idleSlots) do
                if slot.active and slot.skillId then
                    local ss = gameState.skills[slot.skillId]
                    if ss then
                        ss.exp = math.max(0, ss.exp - 5)
                    end
                end
            end
            AddLog("【劳累伤身】饥寒交迫，今日白费了些功夫。")
        end
    end
end

--- 添加日志
function AddLog(text)
    table.insert(gameState.eventLog, 1, {
        text = text,
        time = gameState.gameTime,
    })
    -- 限制日志条数
    while #gameState.eventLog > gameState.maxLogSize do
        table.remove(gameState.eventLog)
    end
end

--- 归隐重历
local function DoRebirth()
    gameState.rebirthCount = gameState.rebirthCount + 1
    gameState.age = 16
    gameState.silver = 20
    gameState.wisdom = gameState.wisdom + 3 + gameState.rebirthCount  -- 重历赠送悟性
    gameState.food = 80
    gameState.hunger = 100
    gameState.stamina = 100
    gameState.noLuckCounter = 0
    -- 保留技能熟练度，清空当前经验
    -- (设计：保留段位，清空当前段位经验进度)
    for _, skill in ipairs(SKILLS) do
        local ss = gameState.skills[skill.id]
        ss.exp = 0
        ss.training = 0
    end
    gameState.eventLog = {}
    AddLog("【归隐重历】大梦一场，重新来过。悟性+" .. (3 + gameState.rebirthCount))
end

-- ============================================================================
-- 挂机主循环（游戏时间驱动）
-- ============================================================================
local function ProcessIdleTick()
    -- 对每个激活的挂机槽执行
    for _, slot in ipairs(gameState.idleSlots) do
        if slot.active and slot.skillId then
            local exp, text = RollIdleTick(slot.skillId)
            if text and text ~= "" then
                AddLog(text)
            end
        end
    end
    
    -- 更新生存值
    UpdateSurvival()
    
    -- 年龄增长（每24小时游戏时间涨1岁，这里简化）
    gameState.age = 16 + math.floor(gameState.gameTime / (3600 * 24 * 30))
end

-- ============================================================================
-- UI 系统
-- ============================================================================
local uiRoot_ = nil
local currentPage_ = "main"  -- main / skills / log / settings

--- 格式化游戏时间
local function FormatGameTime(seconds)
    local days = math.floor(seconds / 86400)
    local hours = math.floor((seconds % 86400) / 3600)
    if days > 0 then
        return days .. "天" .. hours .. "时"
    end
    return hours .. "时"
end

--- 获取技能显示文本
local function GetSkillDisplay(skillId)
    local def = SKILL_MAP[skillId]
    local state = gameState.skills[skillId]
    if not def or not state then return "" end
    
    local rankName = SKILL_RANKS[state.rank]
    local expNeeded = RANK_EXP_REQUIRED[state.rank]
    local pct = math.min(100, math.floor(state.exp / expNeeded * 100))
    return def.name .. "【" .. rankName .. "】" .. pct .. "%"
end

-- ============================================================================
-- UI 页面构建
-- ============================================================================

--- 顶部状态栏
local function CreateStatusBar()
    return UI.Panel {
        id = "statusBar",
        width = "100%",
        padding = { 12, 16 },
        backgroundColor = { 20, 20, 30, 240 },
        borderColor = { 60, 50, 40, 200 },
        borderWidth = 0,
        borderRadiusBottomLeft = 0,
        borderRadiusBottomRight = 0,
        gap = 6,
        children = {
            UI.Label {
                id = "nameLabel",
                text = gameState.name .. " · " .. gameState.age .. "岁",
                fontSize = 16,
                fontColor = { 220, 200, 160, 255 },
                fontWeight = "bold",
            },
            UI.Panel {
                flexDirection = "row",
                gap = 12,
                width = "100%",
                children = {
                    UI.Label {
                        id = "silverLabel",
                        text = "银两:" .. gameState.silver,
                        fontSize = 13,
                        fontColor = { 200, 180, 100, 255 },
                    },
                    UI.Label {
                        id = "wisdomLabel",
                        text = "悟性:" .. gameState.wisdom,
                        fontSize = 13,
                        fontColor = { 150, 200, 255, 255 },
                    },
                    UI.Label {
                        id = "foodLabel",
                        text = "干粮:" .. gameState.food,
                        fontSize = 13,
                        fontColor = { 180, 220, 160, 255 },
                    },
                },
            },
            UI.Panel {
                flexDirection = "row",
                gap = 12,
                width = "100%",
                children = {
                    UI.Label {
                        id = "hungerLabel",
                        text = "饱食:" .. gameState.hunger .. "%",
                        fontSize = 12,
                        fontColor = { 200, 160, 120, 200 },
                    },
                    UI.Label {
                        id = "staminaLabel",
                        text = "体力:" .. gameState.stamina .. "%",
                        fontSize = 12,
                        fontColor = { 120, 200, 160, 200 },
                    },
                    UI.Label {
                        id = "timeLabel",
                        text = "经历:" .. FormatGameTime(gameState.gameTime),
                        fontSize = 12,
                        fontColor = { 160, 160, 180, 200 },
                    },
                },
            },
        },
    }
end

--- 挂机状态面板
local function CreateIdlePanel()
    local slotChildren = {}
    for i, slot in ipairs(gameState.idleSlots) do
        local skillDef = SKILL_MAP[slot.skillId]
        local skillState = gameState.skills[slot.skillId]
        local statusText = "空闲"
        local statusColor = { 100, 100, 100, 200 }
        
        if slot.active and skillDef then
            statusText = skillDef.name .. "【" .. SKILL_RANKS[skillState.rank] .. "】修行中..."
            statusColor = { 180, 220, 160, 255 }
        end
        
        table.insert(slotChildren, UI.Panel {
            id = "idleSlot" .. i,
            width = "100%",
            flexDirection = "row",
            alignItems = "center",
            padding = { 10, 12 },
            backgroundColor = { 30, 35, 45, 200 },
            borderRadius = 8,
            borderWidth = 1,
            borderColor = { 60, 70, 80, 150 },
            gap = 8,
            children = {
                UI.Label {
                    text = "槽" .. i .. ":",
                    fontSize = 13,
                    fontColor = { 140, 140, 160, 255 },
                    width = 36,
                },
                UI.Label {
                    id = "slotStatus" .. i,
                    text = statusText,
                    fontSize = 13,
                    fontColor = statusColor,
                    flex = 1,
                },
                UI.Button {
                    text = "换",
                    fontSize = 12,
                    paddingHorizontal = 10,
                    paddingVertical = 4,
                    onClick = function(self)
                        ShowSkillSelect(i)
                    end,
                },
            },
        })
    end
    
    return UI.Panel {
        id = "idlePanel",
        width = "100%",
        padding = 12,
        gap = 8,
        children = {
            UI.Label {
                text = "— 当前修行 —",
                fontSize = 14,
                fontColor = { 180, 160, 120, 255 },
                textAlign = "center",
                width = "100%",
            },
            table.unpack(slotChildren),
        },
    }
end

--- 事件日志面板
local function CreateLogPanel()
    local logChildren = {}
    local displayCount = math.min(#gameState.eventLog, 15)
    
    for i = 1, displayCount do
        local entry = gameState.eventLog[i]
        local color = { 180, 180, 180, 220 }
        
        -- 根据内容着色
        if string.find(entry.text, "豁然开窍") then
            color = { 255, 215, 0, 255 }
        elseif string.find(entry.text, "灵光一闪") then
            color = { 150, 220, 255, 255 }
        elseif string.find(entry.text, "小有心得") then
            color = { 180, 255, 180, 255 }
        elseif string.find(entry.text, "突破") then
            color = { 255, 180, 50, 255 }
        elseif string.find(entry.text, "▶") then
            color = { 220, 200, 160, 255 }
        elseif string.find(entry.text, "劳累") then
            color = { 255, 120, 120, 255 }
        end
        
        table.insert(logChildren, UI.Label {
            text = entry.text,
            fontSize = 12,
            fontColor = color,
            width = "100%",
            marginBottom = 4,
        })
    end
    
    if #logChildren == 0 then
        table.insert(logChildren, UI.Label {
            text = "尚无事件记录，静待时光流转...",
            fontSize = 12,
            fontColor = { 120, 120, 140, 200 },
            textAlign = "center",
            width = "100%",
        })
    end
    
    return UI.Panel {
        id = "logPanel",
        width = "100%",
        flex = 1,
        padding = 12,
        gap = 2,
        overflow = "hidden",
        children = {
            UI.Label {
                text = "— 江湖见闻 —",
                fontSize = 14,
                fontColor = { 180, 160, 120, 255 },
                textAlign = "center",
                width = "100%",
                marginBottom = 8,
            },
            table.unpack(logChildren),
        },
    }
end

--- 技能列表页面
local function CreateSkillsPage()
    local skillChildren = {}
    
    -- 武学
    table.insert(skillChildren, UI.Label {
        text = "【防身武学】",
        fontSize = 14,
        fontColor = { 255, 180, 120, 255 },
        width = "100%",
        marginBottom = 4,
    })
    
    for _, skill in ipairs(SKILLS) do
        if skill.category == "martial" then
            local state = gameState.skills[skill.id]
            local rankName = SKILL_RANKS[state.rank]
            local expNeeded = RANK_EXP_REQUIRED[state.rank]
            local pct = math.min(100, math.floor(state.exp / expNeeded * 100))
            local trainPct = state.training
            
            table.insert(skillChildren, UI.Panel {
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                padding = { 6, 8 },
                gap = 4,
                children = {
                    UI.Label {
                        text = skill.name,
                        fontSize = 13,
                        fontColor = { 220, 200, 180, 255 },
                        width = 70,
                    },
                    UI.Label {
                        text = rankName,
                        fontSize = 12,
                        fontColor = { 200, 160, 100, 255 },
                        width = 36,
                    },
                    UI.Panel {
                        flex = 1,
                        height = 6,
                        backgroundColor = { 40, 40, 50, 255 },
                        borderRadius = 3,
                        overflow = "hidden",
                        children = {
                            UI.Panel {
                                width = pct .. "%",
                                height = "100%",
                                backgroundColor = { 100, 180, 120, 255 },
                                borderRadius = 3,
                            },
                        },
                    },
                    UI.Label {
                        text = pct .. "%",
                        fontSize = 11,
                        fontColor = { 160, 160, 180, 200 },
                        width = 32,
                        textAlign = "right",
                    },
                },
            })
        end
    end
    
    -- 手艺
    table.insert(skillChildren, UI.Label {
        text = "【谋生手艺】",
        fontSize = 14,
        fontColor = { 120, 200, 180, 255 },
        width = "100%",
        marginTop = 12,
        marginBottom = 4,
    })
    
    for _, skill in ipairs(SKILLS) do
        if skill.category == "craft" then
            local state = gameState.skills[skill.id]
            local rankName = SKILL_RANKS[state.rank]
            local expNeeded = RANK_EXP_REQUIRED[state.rank]
            local pct = math.min(100, math.floor(state.exp / expNeeded * 100))
            
            table.insert(skillChildren, UI.Panel {
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                padding = { 6, 8 },
                gap = 4,
                children = {
                    UI.Label {
                        text = skill.name,
                        fontSize = 13,
                        fontColor = { 200, 220, 200, 255 },
                        width = 70,
                    },
                    UI.Label {
                        text = rankName,
                        fontSize = 12,
                        fontColor = { 160, 200, 160, 255 },
                        width = 36,
                    },
                    UI.Panel {
                        flex = 1,
                        height = 6,
                        backgroundColor = { 40, 40, 50, 255 },
                        borderRadius = 3,
                        overflow = "hidden",
                        children = {
                            UI.Panel {
                                width = pct .. "%",
                                height = "100%",
                                backgroundColor = { 80, 160, 200, 255 },
                                borderRadius = 3,
                            },
                        },
                    },
                    UI.Label {
                        text = pct .. "%",
                        fontSize = 11,
                        fontColor = { 160, 160, 180, 200 },
                        width = 32,
                        textAlign = "right",
                    },
                },
            })
        end
    end
    
    return UI.Panel {
        width = "100%",
        flex = 1,
        padding = 12,
        gap = 2,
        overflow = "hidden",
        children = skillChildren,
    }
end

--- 底部导航栏
local function CreateBottomNav()
    local navItems = {
        { id = "main", label = "修行" },
        { id = "skills", label = "技能" },
        { id = "log", label = "见闻" },
        { id = "rebirth", label = "重历" },
    }
    
    local navChildren = {}
    for _, item in ipairs(navItems) do
        local isActive = (currentPage_ == item.id)
        table.insert(navChildren, UI.Button {
            text = item.label,
            fontSize = 13,
            flex = 1,
            paddingVertical = 10,
            variant = isActive and "primary" or "ghost",
            onClick = function(self)
                if item.id == "rebirth" then
                    DoRebirth()
                    RebuildUI()
                else
                    currentPage_ = item.id
                    RebuildUI()
                end
            end,
        })
    end
    
    return UI.Panel {
        id = "bottomNav",
        width = "100%",
        flexDirection = "row",
        backgroundColor = { 20, 20, 30, 240 },
        borderColor = { 60, 50, 40, 100 },
        borderWidth = 1,
        borderRadiusTopLeft = 0,
        borderRadiusTopRight = 0,
        padding = { 4, 8 },
        gap = 4,
        children = navChildren,
    }
end

--- 技能选择弹窗（简化为切换当前选择）
function ShowSkillSelect(slotIndex)
    -- 循环切换可用技能
    local currentSkillId = gameState.idleSlots[slotIndex].skillId
    local currentIdx = 0
    for i, skill in ipairs(SKILLS) do
        if skill.id == currentSkillId then
            currentIdx = i
            break
        end
    end
    
    local nextIdx = (currentIdx % #SKILLS) + 1
    gameState.idleSlots[slotIndex].skillId = SKILLS[nextIdx].id
    RebuildUI()
end

--- 主页面内容
local function CreateMainContent()
    if currentPage_ == "skills" then
        return CreateSkillsPage()
    elseif currentPage_ == "log" then
        return CreateLogPanel()
    else
        -- 默认主页：挂机面板 + 日志
        return UI.Panel {
            width = "100%",
            flex = 1,
            gap = 0,
            overflow = "hidden",
            children = {
                CreateIdlePanel(),
                CreateLogPanel(),
            },
        }
    end
end

--- 重建 UI
function RebuildUI()
    uiRoot_ = UI.Panel {
        id = "root",
        width = "100%",
        height = "100%",
        backgroundColor = { 15, 15, 25, 255 },
        children = {
            CreateStatusBar(),
            CreateMainContent(),
            CreateBottomNav(),
        },
    }
    UI.SetRoot(uiRoot_, true)
end

-- ============================================================================
-- 引擎生命周期
-- ============================================================================

function Start()
    graphics.windowTitle = CONFIG.Title
    math.randomseed(os.time())
    
    -- 初始化UI
    UI.Init({
        theme = "default-dark",
        scale = UI.Scale.DEFAULT,
    })
    
    -- 添加初始日志
    AddLog("你来到了这个世界，身无长物，唯有一腔热血。")
    AddLog("选择你的修行之路吧。")
    
    -- 构建UI
    RebuildUI()
    
    -- 订阅更新事件
    SubscribeToEvent("Update", "HandleUpdate")
    
    print("=== 人江湖 · 启动完成 ===")
end

function Stop()
    UI.Shutdown()
end

-- 累计时间
local accumulatedTime_ = 0

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    local dt = eventData["TimeStep"]:GetFloat()
    
    -- 应用时间倍率
    local gameDt = dt * CONFIG.TimeScale
    gameState.gameTime = gameState.gameTime + gameDt
    accumulatedTime_ = accumulatedTime_ + gameDt
    
    -- 检查是否需要触发挂机tick
    if gameState.gameTime - gameState.lastTickTime >= CONFIG.IdleTickInterval then
        gameState.lastTickTime = gameState.gameTime
        ProcessIdleTick()
        -- 刷新UI
        RebuildUI()
    end
    
    -- 检查是否触发随机事件
    if gameState.gameTime - gameState.lastEventTime >= CONFIG.EventInterval then
        gameState.lastEventTime = gameState.gameTime
        RollRandomEvent()
        RebuildUI()
    end
    
    -- 每5秒真实时间刷新一次UI中的时间显示
    if accumulatedTime_ >= CONFIG.IdleTickInterval * 0.1 then
        accumulatedTime_ = 0
        -- 更新时间标签
        local timeLabel = uiRoot_ and uiRoot_:FindById("timeLabel")
        if timeLabel then
            timeLabel:SetText("经历:" .. FormatGameTime(gameState.gameTime))
        end
    end
end
