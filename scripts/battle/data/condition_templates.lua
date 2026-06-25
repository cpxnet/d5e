---============================================================
--- 状态效果模板数据
--- 定义每种 Condition 的默认参数和元信息
--- 实际创建由 ConditionRegistry 中的工厂函数处理
---============================================================

local condition_templates = {}

--------------------------------------------------------------
-- DnD 5e 基础状态
--------------------------------------------------------------

condition_templates["frightened"] = {
    name = "恐惧",
    description = "攻击检定劣势，不能自愿靠近恐惧来源",
    category = "debuff",
    defaultDuration = 1,
    saveable = true,
    saveAbility = "WIS",
}

condition_templates["poisoned"] = {
    name = "中毒",
    description = "攻击检定和属性检定劣势",
    category = "debuff",
    defaultDuration = nil,  -- 取决于毒源
    saveable = true,
    saveAbility = "CON",
}

condition_templates["stunned"] = {
    name = "震慑",
    description = "失能，STR/DEX豁免自动失败，被攻击有优势",
    category = "debuff",
    defaultDuration = 1,
    saveable = true,
    saveAbility = "CON",
}

condition_templates["paralyzed"] = {
    name = "麻痹",
    description = "失能，STR/DEX豁免自动失败，被攻击有优势且近战暴击",
    category = "debuff",
    defaultDuration = 1,
    saveable = true,
    saveAbility = "WIS",
}

condition_templates["invisible"] = {
    name = "隐身",
    description = "攻击优势，被攻击劣势，攻击或施法后结束",
    category = "buff",
    defaultDuration = 10,
    concentration = true,
}

condition_templates["blinded"] = {
    name = "目盲",
    description = "攻击检定劣势，被攻击有优势，视力检定自动失败",
    category = "debuff",
    defaultDuration = 1,
    saveable = true,
    saveAbility = "CON",
}

condition_templates["prone"] = {
    name = "倒地",
    description = "攻击劣势，5尺内被攻击优势/远程被攻击劣势，起身消耗半速",
    category = "debuff",
    defaultDuration = nil, -- 需要主动起身
}

condition_templates["restrained"] = {
    name = "束缚",
    description = "速度为0，攻击劣势，被攻击优势，DEX豁免劣势",
    category = "debuff",
    defaultDuration = 1,
    saveable = true,
    saveAbility = "STR",
}

condition_templates["unconscious"] = {
    name = "昏迷",
    description = "失能+倒地，STR/DEX豁免自动失败，被攻击优势，5尺内自动暴击",
    category = "debuff",
    defaultDuration = nil, -- 取决于效果来源
}

--------------------------------------------------------------
-- 法术类状态
--------------------------------------------------------------

condition_templates["blessed"] = {
    name = "祝福",
    description = "攻击检定和豁免检定 +1d4",
    category = "buff",
    defaultDuration = 10,
    concentration = true,
}

condition_templates["hexed"] = {
    name = "妖术诅咒",
    description = "被攻击时额外1d6黯蚀伤害，指定属性检定劣势",
    category = "debuff",
    defaultDuration = 10,
    concentration = true,
}

condition_templates["shield"] = {
    name = "护盾术",
    description = "AC +5 直到下一回合开始",
    category = "buff",
    defaultDuration = 1,
}

condition_templates["mage_armor"] = {
    name = "法师护甲",
    description = "基础AC变为13+DEX修正",
    category = "buff",
    defaultDuration = nil,  -- 战斗持续
}

condition_templates["shield_of_faith"] = {
    name = "信仰护盾",
    description = "AC +2",
    category = "buff",
    defaultDuration = 100,
    concentration = true,
}

condition_templates["concentration"] = {
    name = "集中维持",
    description = "受伤时需CON豁免，失败则中断关联法术",
    category = "mechanic",
    internal = true,  -- 不在UI中显示
}

--------------------------------------------------------------
-- 遭遇特定状态
--------------------------------------------------------------

condition_templates["bestow_curse"] = {
    name = "降咒",
    description = "受诅咒影响（具体效果由施法者选择）",
    category = "debuff",
    defaultDuration = 10,
    concentration = true,
    saveable = true,
    saveAbility = "WIS",
}

condition_templates["banished"] = {
    name = "放逐",
    description = "被放逐到另一位面，失能",
    category = "debuff",
    defaultDuration = 10,
    concentration = true,
}

condition_templates["spirit_guardians"] = {
    name = "灵体守卫",
    description = "范围内敌人回合开始时受到光耀伤害",
    category = "buff",
    defaultDuration = 100,
    concentration = true,
}

condition_templates["vicious_mockery"] = {
    name = "嘲讽",
    description = "下次攻击劣势",
    category = "debuff",
    defaultDuration = 1,
}

condition_templates["guiding_bolt"] = {
    name = "指引之光",
    description = "下次对目标的攻击具有优势",
    category = "debuff",
    defaultDuration = 1,
}

condition_templates["synaptic_static"] = {
    name = "突触静电",
    description = "攻击检定和豁免检定 -1d6",
    category = "debuff",
    defaultDuration = 10,
}

condition_templates["ray_of_enfeeblement"] = {
    name = "衰弱射线",
    description = "力量武器伤害减半",
    category = "debuff",
    defaultDuration = 10,
    concentration = true,
}

condition_templates["phantasmal_killer"] = {
    name = "幻影杀手",
    description = "恐惧 + 每回合结束4d10心灵伤害",
    category = "debuff",
    defaultDuration = 10,
    concentration = true,
    saveable = true,
    saveAbility = "WIS",
}

condition_templates["slow"] = {
    name = "减速",
    description = "AC-2, DEX豁免-2, 速度减半, 无反应动作",
    category = "debuff",
    defaultDuration = 10,
    concentration = true,
    saveable = true,
    saveAbility = "WIS",
}

condition_templates["ray_of_frost_slow"] = {
    name = "冰霜减速",
    description = "移动速度降低 10ft（2 格）",
    category = "debuff",
    defaultDuration = 1,
    speedReduction = 2,  -- 2 格 = 10ft
}

condition_templates["sleep"] = {
    name = "睡眠",
    description = "失去意识，被攻击或被摇醒后苏醒",
    category = "debuff",
    defaultDuration = 10,  -- 1 分钟
    incapacitated = true,
    wakeOnDamage = true,
}

return condition_templates
