--- DnD 5.5e (PHB 2024) Class Data
--- Classes: Fighter, Wizard, Cleric, Rogue (Warlock removed)
--- Level cap: 5
--- @module charbuilder.data.classes

local classes = {}

-- Ordered list of class IDs (display order)
local orderedIds = { "fighter", "wizard", "cleric", "rogue" }

--------------------------------------------------------------------------------
-- FIGHTER / 战士
--------------------------------------------------------------------------------
classes["fighter"] = {
    id = "fighter",
    name = "战士",
    nameEN = "Fighter",
    hitDice = 10,
    hitDiceFixed = 6, -- avg(d10) rounded up
    primaryAbility = { "STR", "DEX" }, -- either
    saveProficiencies = { "STR", "CON" },
    armorProficiencies = { "light", "medium", "heavy", "shields" },
    weaponProficiencies = { "simple", "martial" },
    skillChoices = {
        count = 2,
        from = {
            "acrobatics", "animal_handling", "athletics", "history",
            "insight", "intimidation", "perception", "survival",
        },
    },
    startingEquipment = {
        { type = "armor",  id = "chain_mail",  name = "锁子甲", acBase = 16, acMaxDex = 0 },
        { type = "shield", id = "shield",      name = "盾牌",   acBonus = 2 },
        { type = "weapon", id = "longsword",   name = "长剑" },
    },
    startingEquipmentOptions = {
        {
            label = "A: 重甲近战",
            items = {
                { name = "锁子甲" }, { name = "巨剑" }, { name = "连枷" },
                { name = "标枪 ×8" }, { name = "探险者背包" },
            },
        },
        {
            label = "B: 轻甲远程",
            items = {
                { name = "镶皮甲" }, { name = "弯刀" }, { name = "短剑" },
                { name = "长弓 + 箭 ×20" }, { name = "探险者背包" },
            },
        },
        {
            label = "C: 155 金币自购",
            items = { { name = "155 gp (自行购买装备)" } },
        },
    },
    spellcasting = nil,

    -- Multiclassing
    multiclassRequirement = "STR >= 13",
    multiclassProficiencies = { "light", "medium", "shields", "simple", "martial" },

    subclassLevel = 3,
    subclasses = {
        {
            id = "battle_master",
            name = "战斗大师",
            nameEN = "Battle Master",
            description = "掌握各种战技的战术专家，以精准的招式和军事才能在战场上出奇制胜。",
            features = {
                {
                    level = 3, id = "combat_superiority", name = "战斗优势",
                    description = "获得 4 个优势骰(d8)，学会 3 种战技。优势骰在短休或长休后全部恢复。",
                    resource = {
                        resourceId = "superiority_dice",
                        usesMaxByLevel = { [3] = 4, [4] = 4, [5] = 4 },
                        diceSides = 8,
                        rechargeOn = "short_rest",
                    },
                },
                {
                    level = 3, id = "student_of_war", name = "战争学徒",
                    description = "获得一种工匠工具的熟练项。",
                },
            },
        },
        {
            id = "champion",
            name = "勇士",
            nameEN = "Champion",
            description = "追求极致体能与精准打击的战斗精英，以纯粹的武力和身体素质制胜。",
            features = {
                {
                    level = 3, id = "improved_critical", name = "精准暴击",
                    description = "武器攻击掷出 19 或 20 时即为暴击。",
                    effects = {
                        { type = "passive", tag = "improved_critical", critRange = 19 },
                    },
                },
                {
                    level = 3, id = "remarkable_athlete", name = "卓越运动员",
                    description = "未精通的力量/敏捷/体质检定加上一半熟练加值(向上取整)。",
                    effects = {
                        { type = "passive", tag = "remarkable_athlete" },
                    },
                },
            },
        },
        {
            id = "eldritch_knight",
            name = "奥法骑士",
            nameEN = "Eldritch Knight",
            description = "将武艺与奥术魔法结合的战斗法师，使用防护和塑能法术增强战斗力。",
            spellcasting = {
                ability = "INT",
                type = "known",
                casterLevelFraction = 3, -- 1/3 caster
                cantripsKnown = { [3] = 2 },
                spellsKnown = { [3] = 3, [4] = 4, [5] = 4 },
                spellSlotTable = {
                    [3] = { 2 },
                    [4] = { 3 },
                    [5] = { 3 },
                },
                restrictedSchools = { "abjuration", "evocation" },
                freePickLevels = {}, -- none in L3-5
            },
            features = {
                {
                    level = 3, id = "spellcasting_ek", name = "施法",
                    description = "学习防护系和塑能系法师法术，使用智力作为施法属性。",
                },
                {
                    level = 3, id = "weapon_bond", name = "武器契约",
                    description = "将一件武器与你绑定，你无法被缴械，且可以用附赠动作将绑定武器传送到手中。",
                },
            },
        },
        {
            id = "psi_knight",
            name = "灵能武士",
            nameEN = "Psi Knight",
            stub = true,
            description = "运用灵能力量的战士，以心灵力量增强攻击和防御。（即将推出）",
            features = {
                {
                    level = 3, id = "psionic_power", name = "灵能力量",
                    description = "获得灵能能量骰(d6)，可用于增强攻击、防御或移动。（即将推出）",
                },
            },
        },
    },

    levelTable = {
        [1] = { profBonus = 2, features = { "fighting_style", "second_wind", "weapon_mastery" } },
        [2] = { profBonus = 2, features = { "action_surge" } },
        [3] = { profBonus = 2, features = { "subclass" } },
        [4] = { profBonus = 2, features = { "asi" } },
        [5] = { profBonus = 3, features = { "extra_attack" } },
    },

    features = {
        fighting_style = {
            name = "战斗风格",
            description = "选择一种战斗风格：防御(+1 AC)、决斗(单手武器+2伤害)、巨武器战斗(重武器伤害骰1/2重掷)、双武器战斗(副手攻击加属性调整值)。",
            choices = {
                { id = "defense",       name = "防御",     nameEN = "Defense",             description = "穿戴护甲时，AC+1。",
                    effects = { { type = "ac_bonus", value = 1, condition = "wearing_armor" } } },
                { id = "dueling",       name = "决斗",     nameEN = "Dueling",             description = "单手持握近战武器且无其他武器时，伤害掷骰+2。",
                    effects = { { type = "damage_bonus", value = 2, condition = "one_handed_melee_only" } } },
                { id = "great_weapon",  name = "巨武器战斗", nameEN = "Great Weapon Fighting", description = "双手持握近战武器的伤害掷骰为1或2时，可重掷一次。",
                    effects = { { type = "passive", tag = "great_weapon_fighting" } } },
                { id = "two_weapon",    name = "双武器战斗", nameEN = "Two-Weapon Fighting",   description = "进行双武器攻击时，副手武器的伤害加上属性调整值。",
                    effects = { { type = "passive", tag = "two_weapon_fighting" } } },
            },
        },
        second_wind = {
            name = "再振旗鼓",
            description = "附赠动作恢复 1d10+战士等级 的生命值。每次短休或长休后恢复使用次数。",
            resource = {
                resourceId = "second_wind",
                usesMax = "proficiency_bonus", -- PHB 2024: uses = proficiency bonus
                rechargeOn = "short_rest",
            },
            effects = {
                { type = "heal_self", dice = { count = 1, sides = 10 }, bonusPerClassLevel = 1 },
                { type = "action_cost", cost = "bonus_action" },
            },
        },
        action_surge = {
            name = "动作如潮",
            description = "在你的回合中额外获得一个动作。每次短休或长休后恢复使用次数。",
            resource = {
                resourceId = "action_surge",
                usesMaxByLevel = { [2] = 1, [3] = 1, [4] = 1, [5] = 1 },
                rechargeOn = "short_rest",
            },
            effects = {
                { type = "grant_extra_action" },
            },
        },
        weapon_mastery = {
            name = "武器精通",
            description = "选择三种你已熟练的武器，获得其精通属性。每次长休后可更换一种。",
            masteryCountByLevel = { [1] = 3, [4] = 4 },
            effects = {
                { type = "passive", tag = "weapon_mastery" },
            },
        },
        extra_attack = {
            name = "额外攻击",
            description = "进行攻击动作时可以攻击两次。",
            effects = {
                { type = "passive", tag = "extra_attack", attacksPerAction = 2 },
            },
        },
        asi = {
            name = "属性值提升",
            description = "一项属性值+2 或 两项属性值各+1(上限20)，或选择一个通用专长。",
        },
    },

    description = "战士是武艺精湛的战斗专家，精通各种武器和护甲。无论是前线的重甲骑士还是灵活的决斗者，战士都是战场上最可靠的力量。",
    tag = "前卫/输出",
}

--------------------------------------------------------------------------------
-- WIZARD / 法师
--------------------------------------------------------------------------------
classes["wizard"] = {
    id = "wizard",
    name = "法师",
    nameEN = "Wizard",
    hitDice = 6,
    hitDiceFixed = 4,
    primaryAbility = { "INT" },
    saveProficiencies = { "INT", "WIS" },
    armorProficiencies = {},
    weaponProficiencies = { "dagger", "dart", "sling", "quarterstaff", "light_crossbow" },
    skillChoices = {
        count = 2,
        from = { "arcana", "history", "insight", "investigation", "medicine", "religion" },
    },
    startingEquipment = {
        { type = "weapon",       id = "quarterstaff",   name = "长棍" },
        { type = "arcane_focus", id = "component_pouch", name = "材料包" },
        { type = "spellbook",    id = "spellbook",      name = "法术书" },
    },
    startingEquipmentOptions = {
        {
            label = "A: 标准法师",
            items = {
                { name = "匕首 ×2" }, { name = "奥术法器" },
                { name = "法术书" }, { name = "学者背包" },
            },
        },
        {
            label = "B: 55 金币自购",
            items = { { name = "55 gp (自行购买装备)" } },
        },
    },
    spellcasting = {
        ability = "INT",
        type = "prepared",        -- prepared caster (from spellbook)
        casterLevelFraction = 1,  -- full caster
        cantripsKnown = { [1] = 3, [4] = 4 },
        ritual = true,
        spellbookStart = 6,
        spellsLearnedPerLevel = 2,
        preparedCount = "int_mod + wizard_level", -- min 1
    },
    spellSlotTable = {
        [1] = { 2 },
        [2] = { 3 },
        [3] = { 4, 2 },
        [4] = { 4, 3 },
        [5] = { 4, 3, 2 },
    },

    -- Multiclassing
    multiclassRequirement = "INT >= 13",
    multiclassProficiencies = {},

    subclassLevel = 3,
    subclasses = {
        {
            id = "abjuration",
            name = "防护师",
            nameEN = "School of Abjuration",
            description = "专精防护魔法的法师，善于驱散有害效果和保护盟友。",
            features = {
                {
                    level = 3, id = "abjuration_savant", name = "防护学者",
                    description = "抄录防护系法术的时间和金钱减半。",
                },
                {
                    level = 3, id = "arcane_ward", name = "奥术结界",
                    description = "施放防护系法术时创造魔法结界，生命值等于法师等级×2+智力调整值。",
                    resource = {
                        resourceId = "arcane_ward",
                        hpFormula = "wizard_level * 2 + int_mod",
                        rechargeOn = "long_rest",
                    },
                },
            },
        },
        {
            id = "divination",
            name = "预言师",
            nameEN = "School of Divination",
            description = "洞察未来的先知，以预言和洞察引导队伍避开危险。",
            features = {
                {
                    level = 3, id = "divination_savant", name = "预言学者",
                    description = "抄录预言系法术的时间和金钱减半。",
                },
                {
                    level = 3, id = "portent", name = "预兆",
                    description = "长休后掷两个 d20 并记录结果。可以用记录的结果替代你或任何可见生物的攻击检定、豁免检定或属性检定。",
                    resource = {
                        resourceId = "portent",
                        usesMaxByLevel = { [3] = 2, [4] = 2, [5] = 2 },
                        rechargeOn = "long_rest",
                    },
                },
            },
        },
        {
            id = "evocation",
            name = "塑能师",
            nameEN = "School of Evocation",
            description = "掌握元素能量的法师，释放强大的火焰、闪电和冰霜毁灭敌人。",
            features = {
                {
                    level = 3, id = "evocation_savant", name = "塑能学者",
                    description = "抄录塑能系法术的时间和金钱减半。",
                },
                {
                    level = 3, id = "sculpt_spells", name = "雕塑法术",
                    description = "施放塑能系法术时可保护部分生物免受影响，被保护的生物自动豁免成功且不受伤害。",
                },
            },
        },
        {
            id = "illusion",
            name = "幻术师",
            nameEN = "School of Illusion",
            stub = true,
            description = "精通幻象魔法的法师，以虚假的影像和声音迷惑敌人。（即将推出）",
            features = {
                {
                    level = 3, id = "illusion_savant", name = "幻术学者",
                    description = "抄录幻术系法术的时间和金钱减半。（即将推出）",
                },
                {
                    level = 3, id = "improved_minor_illusion", name = "精进小幻术",
                    description = "施放小幻术(Minor Illusion)时可同时产生声音和图像。（即将推出）",
                },
            },
        },
    },

    levelTable = {
        [1] = { profBonus = 2, features = { "spellcasting", "arcane_recovery" } },
        [2] = { profBonus = 2, features = {} },
        [3] = { profBonus = 2, features = { "subclass" } },
        [4] = { profBonus = 2, features = { "asi" } },
        [5] = { profBonus = 3, features = {} },
    },

    features = {
        spellcasting = {
            name = "施法",
            description = "你是一名奥术施法者。你拥有一本法术书，可以从中准备每日法术。你使用智力作为施法属性。",
        },
        arcane_recovery = {
            name = "奥术恢复",
            description = "短休期间恢复法术位，恢复的法术位等级总和不超过法师等级的一半(向上取整)，且不能包含 6 环及以上法术位。每次长休后恢复使用次数。",
            resource = {
                resourceId = "arcane_recovery",
                usesMaxByLevel = { [1] = 1, [2] = 1, [3] = 1, [4] = 1, [5] = 1 },
                rechargeOn = "long_rest",
            },
            effects = {
                { type = "recover_spell_slots", maxTotalLevel = "half_class_level_ceil", maxSlotLevel = 5 },
            },
        },
        asi = {
            name = "属性值提升",
            description = "一项属性值+2 或 两项属性值各+1(上限20)，或选择一个通用专长。",
        },
    },

    description = "法师是奥术魔法的至高研究者，通过多年的学习和实践掌握了塑造现实的力量。他们的法术书记录着无数法术的奥秘，从微小的戏法到毁天灭地的强大魔法。",
    tag = "输出/控制",
}

--------------------------------------------------------------------------------
-- CLERIC / 牧师
--------------------------------------------------------------------------------
classes["cleric"] = {
    id = "cleric",
    name = "牧师",
    nameEN = "Cleric",
    hitDice = 8,
    hitDiceFixed = 5,
    primaryAbility = { "WIS" },
    saveProficiencies = { "WIS", "CHA" },
    armorProficiencies = { "light", "medium", "shields" },
    weaponProficiencies = { "simple" },
    skillChoices = {
        count = 2,
        from = { "history", "insight", "medicine", "persuasion", "religion" },
    },
    startingEquipment = {
        { type = "armor",       id = "scale_mail",   name = "鳞甲",   acBase = 14, acMaxDex = 2 },
        { type = "shield",      id = "shield",       name = "盾牌",   acBonus = 2 },
        { type = "weapon",      id = "mace",         name = "钉头锤" },
        { type = "holy_symbol", id = "holy_symbol",  name = "圣徽" },
    },
    startingEquipmentOptions = {
        {
            label = "A: 标准牧师",
            items = {
                { name = "锁子甲" }, { name = "盾牌" }, { name = "钉头锤" },
                { name = "圣徽" }, { name = "祭司背包" },
            },
        },
        {
            label = "B: 110 金币自购",
            items = { { name = "110 gp (自行购买装备)" } },
        },
    },
    spellcasting = {
        ability = "WIS",
        type = "prepared",        -- prepared caster (from full list)
        casterLevelFraction = 1,  -- full caster
        cantripsKnown = { [1] = 3, [4] = 4 },
        ritual = true,
        preparedCount = "wis_mod + cleric_level", -- min 1
    },
    spellSlotTable = {
        [1] = { 2 },
        [2] = { 3 },
        [3] = { 4, 2 },
        [4] = { 4, 3 },
        [5] = { 4, 3, 2 },
    },

    -- Multiclassing
    multiclassRequirement = "WIS >= 13",
    multiclassProficiencies = { "light", "medium", "shields" },

    subclassLevel = 3,
    subclasses = {
        {
            id = "life",
            name = "生命领域",
            nameEN = "Life Domain",
            description = "崇拜生命与治愈之力的牧师，是战场上最强大的治疗者。",
            bonusProficiencies = { "heavy" },
            domainSpells = {
                [3] = { "bless", "cure_wounds" },
                [5] = { "lesser_restoration", "spiritual_weapon" },
            },
            features = {
                {
                    level = 3, id = "bonus_proficiency_heavy", name = "额外熟练",
                    description = "获得重甲熟练。",
                },
                {
                    level = 3, id = "disciple_of_life", name = "生命信徒",
                    description = "治疗法术恢复额外的 2+法术环位等级 点生命值。",
                    effects = {
                        { type = "passive", tag = "disciple_of_life", healBonusBase = 2, healBonusPerSlotLevel = 1 },
                    },
                },
            },
        },
        {
            id = "light",
            name = "光明领域",
            nameEN = "Light Domain",
            description = "以光明之力驱散黑暗的牧师，善于使用火焰和光芒法术攻击敌人。",
            domainSpells = {
                [3] = { "burning_hands", "faerie_fire" },
                [5] = { "flaming_sphere", "scorching_ray" },
            },
            features = {
                {
                    level = 3, id = "warding_flare", name = "守护闪光",
                    description = "当你被攻击时，使用反应动作对攻击者施加劣势。每次长休后可使用次数等于感知调整值(最少 1 次)。",
                    resource = {
                        resourceId = "warding_flare",
                        usesMax = "wis_mod_min1",
                        rechargeOn = "long_rest",
                    },
                    effects = {
                        { type = "reaction", tag = "impose_disadvantage_on_attacker" },
                    },
                },
                {
                    level = 3, id = "radiance_of_the_dawn", name = "黎明的光辉",
                    description = "使用引导神力驱散 30 尺内的魔法黑暗，并对敌方生物造成 2d10+牧师等级 的光耀伤害(体质豁免减半)。",
                    effects = {
                        { type = "channel_divinity_option", damage = { count = 2, sides = 10, bonusPerClassLevel = 1, type = "radiant" }, saveAbility = "CON", aoeRange = 30 },
                    },
                },
            },
        },
        {
            id = "trickery",
            name = "诡术领域",
            nameEN = "Trickery Domain",
            stub = true,
            description = "崇拜欺诈与隐匿之神的牧师，擅长幻术和隐秘行动。（即将推出）",
            domainSpells = {
                [3] = { "charm_person", "disguise_self" },
                [5] = { "mirror_image", "pass_without_trace" },
            },
            features = {
                {
                    level = 3, id = "blessing_of_the_trickster", name = "诡术祝福",
                    description = "触碰一个自愿生物，使其隐匿检定具有优势，持续 1 小时。（即将推出）",
                },
            },
        },
        {
            id = "war",
            name = "战争领域",
            nameEN = "War Domain",
            stub = true,
            description = "信仰战神的牧师，将神圣力量与武战技巧结合。（即将推出）",
            bonusProficiencies = { "heavy", "martial" },
            domainSpells = {
                [3] = { "divine_favor", "shield_of_faith" },
                [5] = { "magic_weapon", "spiritual_weapon" },
            },
            features = {
                {
                    level = 3, id = "bonus_proficiency_war", name = "额外熟练",
                    description = "获得重甲和军用武器熟练。（即将推出）",
                },
                {
                    level = 3, id = "war_priest", name = "战争祭司",
                    description = "使用攻击动作后，可以用附赠动作进行一次武器攻击。每次长休后可使用次数等于感知调整值(最少 1 次)。（即将推出）",
                },
            },
        },
    },

    levelTable = {
        [1] = { profBonus = 2, features = { "spellcasting", "channel_divinity" } },
        [2] = { profBonus = 2, features = {} },
        [3] = { profBonus = 2, features = { "subclass" } },
        [4] = { profBonus = 2, features = { "asi" } },
        [5] = { profBonus = 3, features = { "destroy_undead" } },
    },

    features = {
        spellcasting = {
            name = "施法",
            description = "你是一名神圣施法者。你每日从完整牧师法术列表中准备法术。你使用感知作为施法属性。",
        },
        channel_divinity = {
            name = "引导神力",
            description = "获得引导神力：驱散不死生物。每次短休或长休后恢复 1 次使用次数（2级起可使用 2 次）。",
            resource = {
                resourceId = "channel_divinity",
                usesMaxByLevel = { [1] = 1, [2] = 2, [3] = 2, [4] = 2, [5] = 2 },
                rechargeOn = "short_rest",
            },
        },
        destroy_undead = {
            name = "焚灭不死生物",
            description = "驱散不死生物时，CR 1/2 及以下的不死生物直接被消灭。",
            effects = {
                { type = "passive", tag = "destroy_undead", crThreshold = 0.5 },
            },
        },
        asi = {
            name = "属性值提升",
            description = "一项属性值+2 或 两项属性值各+1(上限20)，或选择一个通用专长。",
        },
    },

    description = "牧师是神祇意志的代行者，通过虔诚的信仰获得神圣魔法。他们是战场上的治疗者和守护者，也是不死生物的克星。",
    tag = "前卫/治疗/辅助",
}

--------------------------------------------------------------------------------
-- ROGUE / 游荡者 (New — replaces Warlock)
--------------------------------------------------------------------------------
classes["rogue"] = {
    id = "rogue",
    name = "游荡者",
    nameEN = "Rogue",
    hitDice = 8,
    hitDiceFixed = 5,
    primaryAbility = { "DEX" },
    saveProficiencies = { "DEX", "INT" },
    armorProficiencies = { "light" },
    weaponProficiencies = { "simple", "hand_crossbow", "longsword", "rapier", "shortsword" },
    toolProficiencies = { "thieves_tools" },
    skillChoices = {
        count = 4,
        from = {
            "acrobatics", "athletics", "deception", "insight",
            "intimidation", "investigation", "perception", "performance",
            "persuasion", "sleight_of_hand", "stealth",
        },
    },
    startingEquipment = {
        { type = "armor",  id = "leather",    name = "皮甲",   acBase = 11, acMaxDex = 99 },
        { type = "weapon", id = "rapier",     name = "细剑" },
        { type = "weapon", id = "shortbow",   name = "短弓" },
        { type = "tool",   id = "thieves_tools", name = "盗贼工具" },
    },
    startingEquipmentOptions = {
        {
            label = "A: 标准游荡者",
            items = {
                { name = "皮甲" }, { name = "匕首 ×2" }, { name = "短剑" },
                { name = "短弓 + 箭 ×20" }, { name = "盗贼工具" },
                { name = "窃贼背包" },
            },
        },
        {
            label = "B: 100 金币自购",
            items = { { name = "100 gp (自行购买装备)" } },
        },
    },
    spellcasting = nil,

    -- Multiclassing
    multiclassRequirement = "DEX >= 13",
    multiclassProficiencies = { "light", "thieves_tools" },

    subclassLevel = 3,
    subclasses = {
        {
            id = "arcane_trickster",
            name = "诡术师",
            nameEN = "Arcane Trickster",
            description = "将盗贼技巧与奥术魔法结合的大师，使用幻术和附魔法术辅助行窃和战斗。",
            spellcasting = {
                ability = "INT",
                type = "known",
                casterLevelFraction = 3, -- 1/3 caster
                cantripsKnown = { [3] = 2 },
                spellsKnown = { [3] = 3, [4] = 4, [5] = 4 },
                spellSlotTable = {
                    [3] = { 2 },
                    [4] = { 3 },
                    [5] = { 3 },
                },
                restrictedSchools = { "enchantment", "illusion" },
                freePickLevels = {},
            },
            features = {
                {
                    level = 3, id = "spellcasting_at", name = "施法",
                    description = "学习附魔系和幻术系法师法术，使用智力作为施法属性。",
                },
                {
                    level = 3, id = "mage_hand_legerdemain", name = "法师之手诡术",
                    description = "施放法师之手时手形隐形，可以用它解锁、拆除陷阱或偷取物品。",
                },
            },
        },
        {
            id = "assassin",
            name = "刺客",
            nameEN = "Assassin",
            description = "精通伪装和毒术的冷血杀手，在目标毫无防备时给予致命一击。",
            features = {
                {
                    level = 3, id = "assassinate", name = "暗杀",
                    description = "对未行动的目标攻击具有优势。对措手不及的目标命中自动暴击。",
                    effects = {
                        { type = "passive", tag = "assassinate_advantage" },
                        { type = "passive", tag = "assassinate_auto_crit" },
                    },
                },
                {
                    level = 3, id = "assassin_proficiencies", name = "额外熟练",
                    description = "获得伪装工具和毒药工具的熟练项。",
                },
            },
        },
        {
            id = "soulknife",
            name = "魂刃",
            nameEN = "Soulknife",
            stub = true,
            description = "运用灵能力量凝聚心灵之刃的游荡者，可进行心灵感应交流。（即将推出）",
            features = {
                {
                    level = 3, id = "psionic_power_rogue", name = "灵能力量",
                    description = "获得灵能能量骰(d6)，可用于增强技能检定。（即将推出）",
                },
                {
                    level = 3, id = "psychic_blades", name = "灵能之刃",
                    description = "凝聚灵能力量形成心灵刀刃进行攻击，造成心灵伤害。（即将推出）",
                },
            },
        },
        {
            id = "thief",
            name = "盗贼",
            nameEN = "Thief",
            description = "身手敏捷的窃贼和探险家，擅长快速行动和使用各种工具。",
            features = {
                {
                    level = 3, id = "fast_hands", name = "妙手",
                    description = "可以使用附赠动作进行巧手检定、使用盗贼工具解锁/拆除陷阱、或使用物品动作。",
                },
                {
                    level = 3, id = "second_story_work", name = "飞檐走壁",
                    description = "攀爬不再花费额外移动力。助跑跳跃距离增加等于敏捷调整值(尺)。",
                },
            },
        },
    },

    levelTable = {
        [1] = { profBonus = 2, features = { "sneak_attack", "thieves_cant", "expertise" } },
        [2] = { profBonus = 2, features = { "cunning_action" } },
        [3] = { profBonus = 2, features = { "subclass", "steady_aim" } },
        [4] = { profBonus = 2, features = { "asi" } },
        [5] = { profBonus = 3, features = { "uncanny_dodge" } },
    },

    features = {
        sneak_attack = {
            name = "偷袭",
            description = "每回合一次，当你以灵巧武器或远程武器命中具有优势的攻击时(或目标 5 尺内有你的盟友时)，造成额外伤害。",
            damageByLevel = {
                [1] = "1d6",
                [3] = "2d6",
                [5] = "3d6",
            },
            effects = {
                { type = "passive", tag = "sneak_attack", extraDamageByLevel = { [1] = {1,6}, [3] = {2,6}, [5] = {3,6} } },
            },
        },
        thieves_cant = {
            name = "盗贼暗语",
            description = "你了解盗贼暗语，一种由暗号、隐语和行话组成的秘密语言，可以在普通对话中传递隐秘信息。",
            effects = {
                { type = "passive", tag = "thieves_cant" },
            },
        },
        expertise = {
            name = "专精",
            description = "选择两项你已熟练的技能或盗贼工具，你的熟练加值在这些技能/工具上翻倍。",
            choices = { count = 2, type = "proficient_skills_or_thieves_tools" },
            -- 机械效果由 BCC.setExpertise() 驱动
        },
        cunning_action = {
            name = "灵巧动作",
            description = "你可以使用附赠动作进行冲刺(Dash)、撤离(Disengage)或隐匿(Hide)动作。",
            effects = {
                { type = "passive", tag = "cunning_action", bonusActionOptions = { "dash", "disengage", "hide" } },
            },
        },
        steady_aim = {
            name = "稳固瞄准",
            description = "当你本回合未移动时，可以使用附赠动作获得当前攻击的优势，但本回合速度变为 0。",
            effects = {
                { type = "passive", tag = "steady_aim" },
                { type = "action_cost", cost = "bonus_action" },
            },
        },
        uncanny_dodge = {
            name = "不可思议的闪避",
            description = "当你能看到的攻击者命中你时，你可以使用反应动作将该次攻击的伤害减半。",
            effects = {
                { type = "reaction", tag = "uncanny_dodge", halve_damage = true },
            },
        },
        asi = {
            name = "属性值提升",
            description = "一项属性值+2 或 两项属性值各+1(上限20)，或选择一个通用专长。",
        },
    },

    description = "游荡者是灵巧的技巧大师，依靠精准的攻击和多样的技能在阴影中行动。他们以偷袭造成致命伤害，以灵巧动作灵活走位，是队伍中不可或缺的技巧型角色。",
    tag = "输出/技巧",
}

--------------------------------------------------------------------------------
-- Helper Functions
--------------------------------------------------------------------------------

--- Get ordered list of class IDs for display
---@return string[]
function classes.getOrderedIds()
    return orderedIds
end

--- Get class data by id
---@param id string
---@return table|nil
function classes.get(id)
    return classes[id]
end

--- Check if a character meets multiclass requirements for a target class
--- charAbilities: table with keys STR, DEX, CON, INT, WIS, CHA
---@param classId string
---@param charAbilities table
---@return boolean
function classes.checkMulticlassRequirement(classId, charAbilities)
    local classData = classes[classId]
    if not classData or not classData.multiclassRequirement then return false end

    local req = classData.multiclassRequirement
    -- Parse "X >= 13" or "X >= 13 or Y >= 13"
    for clause in req:gmatch("[^o][^r]*") do
        clause = clause:match("^%s*(.-)%s*$") -- trim
        if clause and clause ~= "" then
            local ability, value = clause:match("(%u+)%s*>=%s*(%d+)")
            if ability and value then
                if (charAbilities[ability] or 0) >= tonumber(value) then
                    return true
                end
            end
        end
    end
    return false
end

--- Get the caster level fraction for a class (including subclass)
--- Returns 0 for non-casters, 1 for full, 2 for half, 3 for third
---@param classId string
---@param subclassId string|nil
---@return number fraction (0, 1, 2, or 3)
function classes.getCasterFraction(classId, subclassId)
    local classData = classes[classId]
    if not classData then return 0 end

    -- Check class-level spellcasting first
    if classData.spellcasting then
        return classData.spellcasting.casterLevelFraction or 1
    end

    -- Check subclass spellcasting
    if subclassId then
        for _, sub in ipairs(classData.subclasses) do
            if sub.id == subclassId and sub.spellcasting then
                return sub.spellcasting.casterLevelFraction or 1
            end
        end
    end

    return 0
end

--- Get subclass data by class and subclass id
---@param classId string
---@param subclassId string
---@return table|nil
function classes.getSubclass(classId, subclassId)
    local classData = classes[classId]
    if not classData then return nil end
    for _, sub in ipairs(classData.subclasses) do
        if sub.id == subclassId then return sub end
    end
    return nil
end

return classes
