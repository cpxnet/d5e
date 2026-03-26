# Screen 导航系统模块规范

> 对应代码：`scripts/screens/`
> 最后更新：2026-03-23

---

## 1. 概述

Screen 系统管理游戏的所有 UI 页面及其生命周期。核心组件是 `ScreenManager`（注册表 + 调度器），所有具体页面实现 `Init/Shutdown` 契约。

## 2. ScreenManager

文件：`scripts/screens/ScreenManager.lua`

### 2.1 职责

- 注册所有 Screen 模块（按名称）
- 管理 Screen 切换（关闭当前 → 打开新页面）
- 向当前活跃 Screen 转发帧更新和输入事件
- 维护非战斗页面的共享背景 viewport（纯黑背景）

### 2.2 公开 API

```lua
ScreenManager.register(name, screen)            -- 注册 Screen 模块
ScreenManager.switchTo(name, params)            -- 切换到指定 Screen
ScreenManager.update(dt)                        -- 转发 Update 给当前 Screen
ScreenManager.onMouseUp(eventType, eventData)   -- 转发鼠标事件
ScreenManager.restoreBackgroundViewport()       -- 恢复黑色背景 viewport
ScreenManager.getCurrentName()                  -- 获取当前 Screen 名称
```

### 2.3 Screen 模块契约

每个 Screen 模块必须导出：

| 方法 | 必选 | 说明 |
|------|------|------|
| `Init(params)` | 必选 | 切换到此页面时调用，`params` 是上一页面传来的参数 |
| `Shutdown()` | 必选 | 离开此页面时调用，清理所有资源 |
| `Update(dt)` | 可选 | 每帧调用 |
| `OnMouseUp(eventType, eventData)` | 可选 | 鼠标弹起事件 |

### 2.4 切换流程

```
switchTo("battle", { encId = "goblin_fight", playerParty = {...} })
  │
  ├─ 1. currentScreen.Shutdown()    -- 清理旧页面
  ├─ 2. currentScreen = screens["battle"]
  └─ 3. currentScreen.Init(params)  -- 初始化新页面
```

## 3. 页面导航图

```
           HubScreen
          ┌────┼────────┐
          ↓    ↓        ↓
   CharLibrary BattleSelect LevelEditor
      │            │
      ↓            ↓
  CharBuilder  PartySelect
                   │
                   ↓
              BattleScreen
```

## 4. 各 Screen 概要

### 4.1 HubScreen（主界面）

- **文件**：`HubScreen.lua`
- **入口**：游戏启动后的第一个页面
- **功能**：三个入口按钮 — 开始战斗、角色库、关卡编辑器
- **导航**：→ BattleSelectScreen / CharLibraryScreen / LevelEditorScreen

### 4.2 CharLibraryScreen（角色库）

- **文件**：`CharLibraryScreen.lua`
- **功能**：显示所有已存档角色（预设 + 用户角色），支持新建/编辑/复制/删除
- **依赖**：`SaveManager` 提供角色列表和操作
- **导航**：→ CharBuilderScreen（新建/编辑）

### 4.3 CharBuilderScreen（角色构建向导）

- **文件**：`CharBuilderScreen.lua`
- **功能**：6 步角色创建向导（职业→种族→背景→属性→熟练项→法术）
- **params**：`{ charId }` — 有则编辑现有角色，无则新建
- **依赖**：`BuildCharacterComp`（数据模型）、`OperationStack`（撤销/重做）、`SaveManager`（持久化）
- **导航**：← CharLibraryScreen（完成/取消）

### 4.4 BattleSelectScreen（遭遇选择）

- **文件**：`BattleSelectScreen.lua`
- **功能**：展示所有可用遭遇，显示元数据（玩家/敌方数量、地图环境）
- **依赖**：`MapDataStore`
- **导航**：→ PartySelectScreen

### 4.5 PartySelectScreen（队伍组建）

- **文件**：`PartySelectScreen.lua`
- **params**：`{ encId }` — 遭遇 ID
- **功能**：从角色库中选择最多 4 名角色组建队伍，预览敌方阵容
- **依赖**：`SaveManager`、`encounters`
- **导航**：→ BattleScreen

### 4.6 BattleScreen（战斗场景）

- **文件**：`BattleScreen.lua`
- **params**：`{ encounterId, playerParty }` — 遭遇 ID + 玩家队伍模板数组
- **功能**：创建 3D 场景、网格、角色模型；集成 BattleManager + BattleUI；管理相机控制
- **依赖**：`BattleGrid`、`BattleManager`、`BattleUI`、`BattleVFX`、`Characters`、`SpawnAdapter`、`BccToBattleAdapter`
- **导航**：← HubScreen（战斗结束）

### 4.7 LevelEditorScreen（关卡编辑器）

- **文件**：`LevelEditorScreen.lua`
- **功能**：地图和遭遇的可视化编辑器，运行时修改数据
- **状态**：部分功能未完成（无持久化）
- **依赖**：`MapDataStore`、`characters`

## 5. 数据流

### 5.1 角色从创建到战斗的流程

```
CharBuilderScreen
  ↓ BCC.serialize() → SaveManager.SaveCharacter(bcc)
  ↓
SaveManager（内存缓存 + clientCloud 异步存储）
  ↓
PartySelectScreen
  ↓ SaveManager.LoadCharacter(id) → BCC 实例
  ↓ BCC:toBattleTemplate() → 战斗模板
  ↓
BattleScreen.Init({ playerParty = [模板1, 模板2, ...] })
  ↓ SpawnAdapter / BccToBattleAdapter → Entity
```

### 5.2 关键格式转换

| 阶段 | 数据格式 | 说明 |
|------|---------|------|
| 构建 | `BuildCharacterComp` 实例 | 完整构建数据，含所有选择记录 |
| 存储 | 序列化 table（JSON 兼容） | `BCC:serialize()` 输出 |
| 队伍选择 | `BCC:getSummary()` | 轻量元数据（名称、职业、HP、AC） |
| 战斗入口 | `BCC:toBattleTemplate()` | 转为 CharacterComp 兼容格式 |
| 战斗运行 | Entity + Components | ECS 运行时格式 |
