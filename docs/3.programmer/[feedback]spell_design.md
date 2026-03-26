# 法术设计反馈

> **用途**: 记录法术电子化适配中的难点、不适合 CRPG 的法术、以及表现层建议
> **参考**: `docs/[ref]35_spell_table.md`（300+ DnD 5e 法术清单）
> **最后更新**: 2026-03-04

---

## 目录

1. [不适合 CRPG 的法术](#1-不适合-crpg-的法术)
2. [实现有显著困难的法术](#2-实现有显著困难的法术)
3. [当前系统设计限制与建议](#3-当前系统设计限制与建议)
4. [表现层建议](#4-表现层建议)

---

## 1. 不适合 CRPG 的法术

以下法术的核心机制与回合制 PvE 战斗格式存在根本性矛盾，建议**直接从实现清单中移除**或做大幅简化。

### 1.1 纯叙事/角色扮演法术（完全不产生战斗效果）

这些法术在桌游中服务于叙事和角色扮演，在纯战斗游戏中没有用武之地：

| 法术 | 环阶 | 原因 |
|------|------|------|
| Alarm 警报术 | 1 | 纯探索/防御机制，无战斗效果 |
| Animal Messenger 动物信使 | 2 | 信息传递，无战斗用途 |
| Arcane Lock 秘法锁 | 2 | 锁定门窗，纯探索工具 |
| Augury 卜筮术 | 2 | DM 提供预示，需要人类仲裁 |
| Beast Sense 野兽知觉 | 2 | 共享野兽感官，探索用途 |
| Commune 通灵术 | 5 | 向神灵问答，需要DM回答 |
| Commune with Nature 与自然沟通 | 5 | 感知周边地形，探索用途 |
| Comprehend Languages 理解语言 | 1 | 翻译语言，无战斗效果 |
| Contact Other Plane 异界知识 | 5 | 向异界实体问问题 |
| Detect Evil and Good 侦测善恶 | 1 | 侦测特定类型生物，探索用途 |
| Detect Magic 侦测魔法 | 1 | 感知魔法存在，探索用途 |
| Detect Poison and Disease 侦测毒素和疾病 | 1 | 侦测毒素，探索用途 |
| Divination 预言术 | 4 | 向神灵问问题 |
| Dream 幻梦 | 5 | 进入他人梦境传递信息 |
| Find Familiar 寻获魔宠 | 1 | 召唤宠物，更多是长期伙伴而非战斗 |
| Find the Path 寻径术 | 6 | 找到最短路径，纯导航 |
| Forbiddance 禁制术 | 6 | 区域防护，更像关卡设计工具 |
| Glyph of Warding 守卫纹章 | 3 | 陷阱设置，施法时间1小时 |
| Identify 鉴定术 | 1 | 鉴定物品属性 |
| Legend Lore 博识之歌 | 5 | 了解传说信息 |
| Locate Animals/Creature/Object | 2-4 | 定位目标，探索用途 |
| Magic Mouth 魔嘴术 | 2 | 留下语音消息 |
| Programmed Illusion 预设幻象 | 6 | 预设触发条件的幻象 |
| Sending 短讯术 | 3 | 远距离通讯 |
| Speak with Animals/Dead/Plants | 1-3 | 与特定对象交谈 |
| Tongues 巧言术 | 3 | 理解和说所有语言 |
| True Seeing 真知术 | 6 | 看穿幻象/变形 |
| Water Breathing 水下呼吸 | 3 | 水下呼吸，环境适应 |
| Water Walk 水面行走 | 3 | 在水面行走 |

### 1.2 需要长时间施法或特殊场景的法术

这些法术施法时间超过 1 动作，在回合制战斗中无法正常使用：

| 法术 | 施法时间 | 原因 |
|------|---------|------|
| Animate Dead 操纵死尸 | 1 分钟 | 施法时间过长，且需要24小时维持 |
| Awaken 启蒙术 | 8 小时 | 不可能在战斗中施放 |
| Astral Projection 星界投影 | 1 小时 | 位面旅行，非战斗场景 |
| Clone 克隆术 | 1 小时 | 制作身体备份，非战斗 |
| Create Undead 创造不死生物 | 1 分钟 | 类似 Animate Dead |
| Drawmij's Instant Summons 卓尔基之瞬间传送 | 1 分钟 | 物品召回 |
| Glyph of Warding 守卫纹章 | 1 小时 | 陷阱设置 |
| Hallow 圣域术 | 24 小时 | 区域祝圣 |
| Heroes' Feast 英雄宴 | 10 分钟 | 进食仪式 |
| Magnificent Mansion 豪宅术 | 1 分钟 | 创建庇护空间 |
| Planar Binding 位面契约 | 1 小时 | 契约仪式 |
| Sequester 封印术 | 1 分钟 | 隐藏物品/生物 |
| Simulacrum 拟像术 | 12 小时 | 创建复制体 |
| Symbol 徽记术 | 1 分钟 | 陷阱设置 |
| Temple of the Gods 神殿 | 1 小时 | 创建建筑 |
| True Resurrection 真正复活 | 1 小时 | 复活仪式 |

### 1.3 效果过于抽象或依赖DM裁决

| 法术 | 原因 |
|------|------|
| Wish 祈愿术 | 可复制任意8环以下法术，需要DM裁决非标准效果 |
| Antipathy/Sympathy | 10 天持续，长距离心灵效果，更像关卡设计 |
| Befuddlement 摧心术 | 30 天回复周期，超出战斗时间范围 |
| Contingency 应急法术 | 预设触发条件，AI 无法有意义地使用 |
| Imprisonment 禁锢术 | 1 分钟施法，多种特殊模式 |
| Mirage Arcane 海市蜃楼 | 改变大范围地形外观，10 天 |
| Modify Memory 修改记忆 | 修改目标记忆，纯叙事 |
| Seeming 易容术 | 改变外貌，非战斗 |

---

## 2. 实现有显著困难的法术

以下法术理论上适合 CRPG，但实现难度高，需要针对性的系统扩展。

### 2.1 持续地形/区域效果

**核心问题**: 当前系统没有"持续区域效果"的概念。格子上不能存在持续的魔法区域。

| 法术 | 环阶 | 效果 | 所需系统扩展 |
|------|------|------|-------------|
| Wall of Fire 火墙术 | 4 | 创建火墙，经过/结束回合时受伤 | 需要 TerrainEffectSystem |
| Wall of Stone 石墙术 | 5 | 创建石墙，阻挡移动和视线 | 需要地形阻挡系统 |
| Wall of Force 力墙术 | 5 | 不可摧毁的墙壁 | 需要地形阻挡系统 |
| Blade Barrier 剑刃护壁 | 6 | 旋转利刃墙壁 | 需要 TerrainEffectSystem |
| Cloud of Daggers 匕首云 | 2 | 5尺区域持续伤害 | 需要持续区域标记 |
| Cloudkill 死云术 | 5 | 毒雾区域，每回合移动 | 需要移动的区域效果 |
| Entangle 纠缠术 | 1 | 地面长出植物，限制移动 | 需要地形修改系统 |
| Fog Cloud 雾术 | 1 | 遮蔽区域，影响视线和攻击 | 需要视线遮蔽系统 |
| Grease 油腻术 | 1 | 地面打滑，DEX 豁免否则倒地 | 需要地形效果 |
| Moonbeam 月火术 | 2 | 可移动的光柱区域伤害 | 需要可移动区域 |
| Spike Growth 荆棘丛生 | 2 | 地面长刺，移动时受伤 | 需要地形伤害系统 |
| Spirit Guardians 灵体守卫 | 3 | 以施法者为中心的移动光环 | **已有 Condition 基础实现**，但光环触发逻辑不完善 |
| Stinking Cloud 恶臭之云 | 3 | 恶心区域，CON 豁免 | 需要持续区域 |
| Web 蛛网术 | 2 | 困难地形 + DEX 豁免否则被束缚 | 需要地形效果 |

**建议**: 设计一个通用的 `TerrainEffectComp` 组件，可以标记格子上的持续效果（伤害区、困难地形、视线遮蔽等），并在 StartTurnStep/MoveStep 中检查。

### 2.2 召唤/创造实体

**核心问题**: 当前系统没有在战斗中动态创建新 Entity 的机制。

| 法术 | 环阶 | 召唤物 | 难度 |
|------|------|--------|------|
| Conjure Animals 召唤动物 | 3 | 1-8 只野兽 | 高（多实体管理） |
| Conjure Elemental 召唤元素 | 5 | 1 个元素生物 | 高 |
| Conjure Minor Elementals | 4 | 多个小元素 | 高 |
| Conjure Woodland Beings | 4 | 多个精类 | 高 |
| Find Steed 寻获战马 | 2 | 1 匹战马 | 中 |
| Animate Objects 活化物件 | 5 | 多个物件 | 很高（需要新数据面板） |
| Bigby's Hand 毕格比之手 | 5 | 1 个魔法手掌 | 很高（独立实体+多动作模式） |

**建议**: 如果要支持召唤类法术，需要：
1. `SummonCommand` — 在战场上创建新 Entity
2. 召唤物的数据模板（类似 characters.lua 但更轻量）
3. AI 控制或玩家控制的切换
4. 先攻插入逻辑

### 2.3 变形/形态变化

**核心问题**: 需要临时替换角色的全部属性数据。

| 法术 | 环阶 | 效果 |
|------|------|------|
| Polymorph 变形术 | 4 | 目标变为野兽，使用野兽数据 |
| Animal Shapes 动物形态 | 8 | 多目标变形 |
| Shapechange 变形术（高等） | 9 | 施法者变为任何生物 |
| True Polymorph 真正变形 | 9 | 永久变形 |

**建议**: 需要一个 `TransformCondition`，在 Condition 生效时备份并替换 CharacterComp 的属性，过期时恢复。

### 2.4 需要"反应"时机的法术

**当前状态**: DeclareCommand 已支持反应（用于 Shield 和 Counterspell），但仅限于"被攻击时"和"看到施法时"两个触发点。

| 法术 | 触发时机 | 当前支持 |
|------|---------|---------|
| Shield 护盾术 | 被攻击命中时 | ✅ 已实现 |
| Counterspell 法术反制 | 看到他人施法时 | ✅ 已实现 |
| Absorb Elements 元素吸收 | 受到元素伤害时 | ❌ 需要新触发点 |
| Feather Fall 羽落术 | 坠落时 | ❌ 无坠落机制 |
| Hellish Rebuke 地狱斥责 | 被伤害时 | ❌ 需要"受伤后反应"触发点 |

**建议**: 在 DamageStep 完成后增加一个反应窗口，允许受伤方使用反应法术。

### 2.5 多阶段/每回合动作法术

**核心问题**: 部分法术在施放后的后续回合仍需要消耗动作/附赠动作来维持效果或产生新效果。

| 法术 | 后续行动 |
|------|---------|
| Call Lightning 召雷术 | 每回合可用动作再次召唤闪电 |
| Flaming Sphere 燃烧法球 | 每回合可用附赠动作移动法球 |
| Heat Metal 灼热金属 | 每回合可用附赠动作再次造成伤害 |
| Moonbeam 月火术 | 每回合可用动作移动光柱 |
| Spiritual Weapon 灵体武器 | 每回合可用附赠动作攻击 |
| Witch Bolt 女巫箭 | 每回合可用动作自动造成伤害 |

**建议**: 这类法术需要一个"持续法术管理器"，在施法者的 CommandInput 阶段提供额外的操作选项。可以用一个特殊的 Condition 来标记施法者持有活跃的持续法术，并在 UI 中显示对应的操作按钮。

---

## 3. 当前系统设计限制与建议

### 3.1 targetType 缺少"敌方多目标"

**问题**: 当前 targetType 有 `"allies"`（多个友方）但没有 `"enemies"`（多个敌方）。Bane、Hold Person 等需要选择多个敌方目标的法术无法精确表达。

**建议**: 添加 `"enemies"` targetType，行为类似 `"allies"` 但选择敌方实体。

### 3.2 damage 只支持双伤害类型

**问题**: 当前 `onFail` 仅支持 `damage` 和 `damage2` 两个伤害字段。如果有三种以上伤害类型的法术，需要扩展。

**建议**: 将 `damage` 改为 `damages` 数组格式：
```lua
onFail = {
    damages = {
        { count = 2, sides = 8, bonus = 0, type = "bludgeoning" },
        { count = 4, sides = 6, bonus = 0, type = "cold" },
    },
}
```
需同步修改 SpellResolver 的处理逻辑。

### 3.3 1d4 bonus 被简化为固定值

**问题**: Bless 的 +1d4 被简化为 +2，Bane 也是。这在概率上有差异（1d4 平均 2.5，但有方差）。

**建议**: 短期可接受。长期如果需要精确掷骰，可以在 Context 中增加 `pendingDice` 数组，由 Step 执行时统一掷骰。

### 3.4 repeatSave 未完全实现

**问题**: `repeatSave = true` 标记了"每回合结束可重骰豁免"，但具体逻辑需要在对应的 Condition 的 `onTurnEnd()` 中实现。当前 ParalyzedCondition 没有处理 repeatSave。

**建议**: 在 ConditionBase 中增加通用的 `repeatSave` 支持：如果创建 Condition 时带有 `repeatSave` 参数，自动在 `onTurnEnd()` 中调度一个 SavingThrowStep。

### 3.5 requiresHit 的效果链接

**问题**: Ray of Frost 的 `applyCondition` 带有 `requiresHit = true`，表示仅在前面的 spellAttack 命中时触发。但当前 SpellResolver 按顺序处理 effects，不会自动检查前面的攻击是否命中。

**现状**: 这个字段在 SpellResolver 中未被完整处理。当前的 Ray of Frost 实际上是攻击和减速独立处理的。

**建议**: 增加 effect 间的依赖标记，或在 SpellResolver 中跟踪前面攻击的结果。

---

## 4. 表现层建议

### 4.1 法术施放动画分类

建议按法术的视觉特征进行动画模板分类，避免为每个法术单独制作动画：

| 动画模板 | 适用法术 | 视觉特征 |
|---------|---------|---------|
| **投射物** | Fire Bolt, Ray of Frost, Guiding Bolt, Eldritch Blast | 从施法者飞向目标的光线/球体 |
| **多投射物** | Scorching Ray, Magic Missile | 多条光线/飞弹同时或依次飞出 |
| **区域爆炸** | Fireball, Ice Storm | 目标区域扩散的爆炸效果 |
| **锥形扩散** | Burning Hands, Cone of Cold | 从施法者手掌扩散的锥形效果 |
| **直线贯穿** | Lightning Bolt | 一条直线贯穿多个目标 |
| **自身光环** | Shield, Mage Armor, Bless | 在角色身上/周围出现的光圈/护盾 |
| **目标光环** | Hold Person, Hex, Banishment | 目标身上出现的束缚/诅咒效果 |
| **治疗光效** | Healing Word, Mass Cure Wounds | 温暖的光芒从上方/内部散发 |
| **传送** | Misty Step, Dimension Door | 消失 → 出现的粒子效果 |
| **地面效果** | Entangle, Web, Grease | 地面材质变化/植物生长 |

### 4.2 伤害类型配色建议

建议统一伤害类型的视觉配色，保持一致的视觉语言：

| 伤害类型 | 建议主色 | 粒子风格 |
|---------|---------|---------|
| fire 火焰 | 橙红 #FF4500 | 火焰粒子、火花 |
| cold 冰冻 | 冰蓝 #00BFFF | 冰晶、雪花粒子 |
| lightning 闪电 | 亮黄 #FFD700 | 电弧、闪光 |
| force 力场 | 紫蓝 #8A2BE2 | 透明能量波 |
| radiant 光耀 | 金白 #FFFACD | 光束、光环 |
| necrotic 黯蚀 | 暗紫 #4B0082 | 黑雾、骷髅 |
| psychic 心灵 | 粉紫 #DA70D6 | 扭曲波纹 |
| acid 强酸 | 荧光绿 #7FFF00 | 液滴、冒泡 |
| thunder 雷鸣 | 灰白 #C0C0C0 | 冲击波、音波纹 |
| poison 毒素 | 暗绿 #006400 | 毒雾、气泡 |

### 4.3 状态效果的视觉反馈

| 状态类型 | 建议视觉表现 |
|---------|-------------|
| buff（增益） | 角色脚下/身上的**上升光环**，颜色偏暖（金色、绿色） |
| debuff（减益） | 角色身上的**下沉/缠绕效果**，颜色偏暗（紫色、红色） |
| 失能（stunned/paralyzed） | 角色头上旋转的**星星/闪电**图标 + 角色变灰 |
| 隐身（invisible） | 角色**半透明** + 轻微折射效果 |
| 专注维持 | 施法者脚下持续的**魔法阵** + 到目标的淡淡连线 |
| 恐惧 | 角色头上的**感叹号** + 微微颤抖动画 |

### 4.4 战斗日志的信息层次

建议战斗日志使用颜色编码区分信息类型：

| 信息类型 | 建议颜色 | 示例 |
|---------|---------|------|
| 攻击命中 | 白色 | "◆ 埃尔文 对 哥布林 发动攻击（17 vs AC 13）— 命中！" |
| 暴击 | 金色 | "★ 暴击！伤害翻倍！" |
| 伤害 | 红色 | "→ 造成 12 点火焰伤害" |
| 治疗 | 绿色 | "→ 恢复 8 点生命值" |
| 豁免成功 | 灰色 | "○ 哥布林 敏捷豁免成功（18 vs DC 15）" |
| 豁免失败 | 橙色 | "● 哥布林 敏捷豁免失败（8 vs DC 15）" |
| 状态施加 | 紫色 | "▸ 哥布林 陷入恐惧状态" |
| 状态移除 | 青色 | "▹ 哥布林 的恐惧状态结束" |
| 法术施放 | 蓝色 | "✦ 瑟拉 施放 祝福术（1 环）" |
| 击杀 | 深红 | "✘ 哥布林 被击败！" |

### 4.5 AOE 目标选择的 UI 建议

对于 AOE 法术（Fireball、Lightning Bolt 等），建议在选择目标时：

1. **显示影响范围预览** — 高亮将受影响的格子（红色半透明覆盖层）
2. **显示受影响目标数量** — 在 UI 上显示"将影响 N 个目标"
3. **区分友敌** — 如果 AOE 会波及友方，用不同颜色高亮友方目标
4. **锥形/直线的方向指示** — 用箭头或扇形预览区域方向

### 4.6 施法动作序列建议

一次法术施放的完整表现序列建议：

```
1. 施法者播放"施法动作"动画（抬手/挥杖）  ~0.5s
2. 法术名称文字浮现在施法者头顶            ~0.3s
3. 投射物/效果动画播放                      ~0.5-1.0s
4. 命中/豁免判定结果显示                    ~0.3s
5. 伤害数字浮动显示在目标头顶               ~0.5s
6. 状态图标出现在目标状态栏                 ~0.2s
```

**总时长建议**: 单目标法术 ~2s，AOE 法术 ~2.5s，多束法术每束之间间隔 ~0.3s。

应确保有"快进"或"跳过动画"选项，让玩家在熟悉后可以加速战斗节奏。

---

*文档结束*
