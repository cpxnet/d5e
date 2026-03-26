# UI 使用说明

> 本文档帮助你了解引擎 UI 系统的全部能力，并提供向 AI 描述 UI 需求的标准格式。
>
> **阅读顺序建议**：先看"控件速查表"了解有什么，再看"布局系统"了解怎么排，最后看"需求描述规范"了解怎么告诉 AI。

---

## 目录

1. [控件速查表](#1-控件速查表)
2. [布局系统](#2-布局系统)
3. [视觉样式](#3-视觉样式)
4. [图片资源与切图规范](#4-图片资源与切图规范)
5. [主题与颜色](#5-主题与颜色)
6. [事件与交互](#6-事件与交互)
7. [动画与过渡](#7-动画与过渡)
8. [需求描述规范](#8-需求描述规范)
9. [常用布局模式](#9-常用布局模式)
10. [注意事项](#10-注意事项)

---

## 1. 控件速查表

### 1.1 布局类

| 控件 | 用途 | 关键属性 |
|------|------|----------|
| **Panel** | 通用容器，一切布局的基础 | `width`, `height`, `flexDirection`, `gap`, `padding`, `backgroundColor`, `borderRadius`, `overflow` |
| **Label** | 文本显示 | `text`, `fontSize`, `fontColor`, `fontWeight`, `textAlign`, `maxLines`, `whiteSpace`("normal"=自动换行) |
| **Divider** | 分隔线 | `orientation`("horizontal"/"vertical"), `variant`("solid"/"dashed"/"dotted"), `label` |
| **ScrollView** | 可滚动容器 | `scrollX`, `scrollY`, `showScrollbar`, `bounces`, `scrollSnapType` |
| **SimpleGrid** | 等宽列网格 | `columns`, `gap`, `minColumnWidth`(响应式) |
| **SafeAreaView** | 刘海屏安全区适配 | 包裹内容即可 |

**辅助快捷方式**：

| 快捷方式 | 等价于 |
|----------|--------|
| `UI.Row { ... }` | `Panel { flexDirection = "row", ... }` |
| `UI.Column { ... }` | `Panel { flexDirection = "column", ... }` |
| `UI.Spacer()` | 弹性空白，把兄弟元素推向两端 |
| `UI.Box(w, h)` | 固定尺寸空盒子，用于占位 |
| `UI.ButtonGroup { ... }` | 自动换行的按钮组 |

### 1.2 输入类

| 控件 | 用途 | 关键属性 |
|------|------|----------|
| **Button** | 按钮 | `text`, `variant`("primary"/"secondary"/"danger"/"success"), `disabled`, `onClick` |
| **TextField** | 文本输入 | `value`, `placeholder`, `password`, `maxLength`, `onChange`, `onSubmit` |
| **Checkbox** | 复选框 | `checked`, `label`, `onChange` |
| **Toggle** | 开关 | `checked`, `onChange` |
| **Slider** | 滑块 | `value`, `min`, `max`, `step`, `onChange`, `onChangeEnd` |
| **Stepper** | 数字加减 | `value`, `min`, `max`, `step`, `onChange` |
| **Rating** | 星级评分 | `value`, `max`, `size`, `allowHalf`, `onChange` |

### 1.3 选择类

| 控件 | 用途 | 关键属性 |
|------|------|----------|
| **Dropdown** | 下拉选择器 | `options`=[{value, label}], `value`, `placeholder`, `onChange` |
| **DatePicker** | 日期选择 | `value`={year, month, day}, `format`, `onChange` |
| **TimePicker** | 时间选择（滚轮） | `hour`, `minute`, `use24Hour`, `showSeconds`, `onChange` |
| **ColorPicker** | 颜色选择 | `value`={r,g,b,a}, `showAlpha`, `onChange` |
| **Calendar** | 完整日历 | `selectedDate`, `onSelect` |
| **Menu** | 上下文菜单 | `items`=[{label, onClick}] |
| **Tree** | 树形结构 | `data`=[{id, label, children}], `onSelect` |

### 1.4 展示类

| 控件 | 用途 | 关键属性 |
|------|------|----------|
| **Card** | 卡片容器 | `variant`("elevated"/"outlined"/"filled"), `elevation`(0-5), `header`, `coverImage`, `coverHeight` |
| **Badge** | 徽标/角标 | `content`, `variant`, `dot`, `max`, `pulse`, `position` |
| **Chip** | 标签/筛选 | `label`, `variant`("filled"/"outlined"/"soft"), `color`("primary"等), `deletable`, `selectable` |
| **Avatar** | 头像 | `src`, `name`(自动首字母), `size`("xs"/"sm"/"md"/"lg"/"xl"/数字), `shape`, `status` |
| **Alert** | 警告消息框 | `title`, `message`, `severity`("info"/"success"/"warning"/"error"), `closable` |
| **Tooltip** | 悬停提示 | `content`, `position`("top"/"bottom"/"left"/"right"), `delay` |
| **Skeleton** | 加载占位 | `variant`("text"/"rectangular"/"circular"), `animation`("pulse"/"wave"), `lines` |
| **RichText** | 富文本 | `text`(支持 **bold** *italic*) |
| **ProgressBar** | 进度条 | `value`(0-1), `variant`, `showLabel`, `indeterminate` |

### 1.5 导航类

| 控件 | 用途 | 关键属性 |
|------|------|----------|
| **Tabs** | 标签页 | `tabs`=[{id, label, content}], `activeTab`, `variant`("line"/"enclosed"/"pills"), `onChange` |
| **Breadcrumb** | 面包屑 | `items`=[{label, onClick}], `separator` |
| **Pagination** | 分页 | `currentPage`, `totalPages`, `onChange` |

### 1.6 容器类

| 控件 | 用途 | 关键属性 |
|------|------|----------|
| **Accordion** | 折叠面板 | `items`=[{id, title, content}], `allowMultiple`, `variant` |
| **Carousel** | 轮播 | `items`=[widget...], `autoPlay`, `interval`, `showDots`, `showArrows` |
| **Timeline** | 时间线 | `items`=[{title, description, status}] |
| **Table** | 数据表格 | `columns`=[{key, title, width}], `data`=[{...}], `onRowClick` |
| **List** | 简单列表 | `items`=[{label, value}], `onItemClick` |

### 1.7 浮层类

| 控件 | 用途 | 关键属性 |
|------|------|----------|
| **Modal** | 模态对话框 | `title`, `size`("sm"/"md"/"lg"/"xl"/"fullscreen"), `closeOnOverlay`, `onClose` |
| **Drawer** | 侧边抽屉 | `position`("left"/"right"/"top"/"bottom"), `size`(宽度/高度) |
| **Popover** | 浮动面板 | `placement`, `trigger`("click"/"hover"), `content`, `showArrow` |
| **Toast** | 临时通知 | `UI.Toast.Show(msg, {duration, variant, position})` |

**快捷方法**：

```
UI.Modal.Confirm({ title, message, onConfirm })   -- 确认对话框
UI.Modal.Alert({ title, message })                 -- 提示对话框
UI.Toast.Show("消息", { variant = "success" })     -- 临时提示
```

### 1.8 高级/游戏专用组件

| 组件 | 用途 | 适用场景 |
|------|------|----------|
| **VirtualList** | 高性能长列表（仅渲染可见项） | 排行榜、物品列表、10000+ 条数据 |
| **ChatWindow** | 聊天窗口 | MMO 聊天、消息系统 |
| **DragDropContext** | 拖拽系统 | 背包拖拽、排序 |
| **ItemSlot** | 物品格子 | RPG 背包 |
| **ItemTooltip** | 物品悬浮提示 | RPG 装备信息 |
| **InventoryManager** | 背包管理器 | RPG 完整背包系统 |
| **SkillTree** | 技能树 | RPG 天赋/技能系统 |

---

## 2. 布局系统

引擎使用 **Yoga Flexbox** 布局（React Native 同款引擎），与 CSS Flexbox 类似但有几个重要差异。

### 2.1 核心概念

```
flexDirection: 主轴方向
  "column"  → 纵向排列（默认）
  "row"     → 横向排列

justifyContent: 主轴对齐
  "flex-start"（默认）/ "center" / "flex-end"
  "space-between" / "space-around" / "space-evenly"

alignItems: 交叉轴对齐
  "stretch"（默认）/ "flex-start" / "center" / "flex-end" / "baseline"
```

### 2.2 尺寸

| 写法 | 含义 |
|------|------|
| `width = 200` | 固定 200 基准像素 |
| `width = "50%"` | 父容器宽度的 50% |
| `width = "auto"` | 根据内容自适应（默认） |
| `minWidth = 100` | 最小宽度约束 |
| `maxWidth = 500` | 最大宽度约束 |
| `aspectRatio = 16/9` | 宽高比（设一维自动算另一维） |

### 2.3 弹性布局

| 属性 | 作用 | 默认值 |
|------|------|--------|
| `flexGrow = 1` | 填充剩余空间 | 0 |
| `flexShrink = 1` | 允许收缩（防溢出） | **0**（与 CSS 不同！） |
| `flexBasis = 0` | 弹性计算起始尺寸 | auto |
| `flex = 1` | 简写 (grow=1, shrink=1, basis=0) | - |
| `flexWrap = "wrap"` | 允许换行 | "no-wrap" |

### 2.4 间距

```
gap = 8                    -- 子元素间距（行列统一）
rowGap = 8, columnGap = 16 -- 行列分别设置

padding = 16               -- 内边距（四边）
paddingHorizontal = 16     -- 左右内边距
paddingVertical = 8        -- 上下内边距
padding = {10, 20, 30, 40} -- CSS shorthand：上/右/下/左

margin = 16                -- 外边距（同 padding 格式）
margin = "auto"            -- 自动居中
```

### 2.5 定位

| 方式 | 说明 |
|------|------|
| `position = "relative"` | 默认，参与 flex 布局流 |
| `position = "absolute"` | 脱离布局流，用 `top/right/bottom/left` 定位 |
| `position = "fixed"` | 相对于视口固定，不随滚动 |
| `position = "sticky"` | 滚动到顶部后固定（仅 ScrollView 内有效） |

### 2.6 与 CSS 的关键差异

| | CSS | 本引擎 (Yoga) |
|---|-----|---------------|
| flexDirection 默认 | row | **column** |
| flexShrink 默认 | 1 | **0**（子元素可能溢出！） |
| 盒模型 | content-box | **border-box** |

---

## 3. 视觉样式

### 3.1 背景

```
backgroundColor = {59, 130, 246, 255}    -- RGBA 纯色

backgroundGradient = {                    -- 线性渐变
    type = "linear",
    direction = "to-bottom",              -- 或 "to-right" / 角度数字
    from = {59, 130, 246, 255},
    to = {147, 51, 234, 255},
}

backgroundGradient = {                    -- 径向渐变
    type = "radial",
    innerRadius = 0, outerRadius = 100,
    from = {255, 255, 255, 255},
    to = {0, 0, 0, 255},
}

backdropBlur = 10                         -- 背景模糊（近似效果）
```

### 3.2 圆角

```
borderRadius = 8                          -- 统一圆角
borderRadius = {8, 16, 8, 16}            -- 分别: 左上/右上/右下/左下
borderRadiusTopLeft = 12                  -- 单角覆盖
```

### 3.3 边框

```
borderWidth = 1                           -- 统一边框
borderColor = {200, 200, 200, 255}
borderWidth = {1, 2, 3, 4}              -- CSS shorthand：上/右/下/左
borderTopWidth = 2                        -- 单边
borderTopColor = {255, 0, 0, 255}
```

### 3.4 阴影

```
-- 简单阴影
shadowBlur = 4
shadowColor = {0, 0, 0, 40}

-- 多重阴影（更精细）
boxShadow = {
    { x = 0, y = 2, blur = 8, spread = 0, color = {0, 0, 0, 40} },
    { x = 0, y = 1, blur = 3, color = {0, 0, 0, 20}, inset = true },  -- 内阴影
}
```

### 3.5 变换

```
opacity = 0.5                -- 透明度 0-1
scale = 1.5                  -- 缩放
rotate = 45                  -- 旋转角度
translateX = 10              -- 水平平移
translateY = 20              -- 垂直平移
transformOrigin = "center"   -- 变换原点
```

### 3.6 裁剪

```
overflow = "hidden"           -- 裁剪溢出的子元素
clipPath = "circle"           -- 圆形裁剪
clipPath = "ellipse"          -- 椭圆裁剪
```

### 3.7 其他

```
visibility = "hidden"         -- 隐藏但保留布局空间
zIndex = 10                   -- 同级渲染排序
blendMode = "lighter"         -- 混合模式
```

---

## 4. 图片资源与切图规范

### 4.1 背景图片

任何控件都可以设置背景图片：

```
backgroundImage = "Textures/UI/bg.png"   -- 图片路径（相对于 assets/）
backgroundFit = "cover"                   -- 填充模式
```

| backgroundFit | 说明 |
|---------------|------|
| `"fill"` | 拉伸填满，可能变形 |
| `"contain"` | 完整显示，可能留白 |
| `"cover"` | 裁剪填满，不变形 |
| `"sliced"` | 九宫格拉伸（见下文） |

### 4.2 九宫格切图

用于可拉伸的 UI 元素（按钮底图、面板边框、对话框背景等）：

```
backgroundImage = "Textures/UI/panel_bg.png"
backgroundFit = "sliced"
backgroundSlice = { top = 12, right = 12, bottom = 12, left = 12 }
```

**`backgroundSlice` 的四个值**表示图片四边**不被拉伸**的区域像素数：

```
        top = 12
    ┌──────────────────┐
    │  左上角  │ 拉伸 │ 右上角  │
l=12├─────────┼───────┼────────┤
    │  拉伸   │ 拉伸 │ 拉伸   │
    ├─────────┼───────┼────────┤
    │  左下角  │ 拉伸 │ 右下角  │  bottom = 12
    └──────────────────┘
                          right = 12
```

**切图建议**：
- 四角装饰区域不要太大，一般 8~20 像素够用
- 中间可拉伸区域至少保留 1 像素
- 导出为 PNG，保留透明通道

### 4.3 图片叠色

给图片叠加颜色（用于压暗、高亮、禁用状态等）：

```
backgroundImage = "Textures/UI/portrait.png"
backgroundFit = "cover"
imageTint = {115, 115, 115, 255}     -- 压暗到 ~45%
imageTint = {255, 100, 100, 255}     -- 偏红
imageTint = "#737373"                -- 也支持 hex 字符串
```

### 4.4 资源目录约定

```
assets/
├── Textures/
│   ├── UI/                  -- UI 切图
│   │   ├── btn_primary.png
│   │   ├── panel_bg.png
│   │   └── icons/
│   │       ├── coin.png
│   │       ├── gem.png
│   │       └── heart.png
│   └── Game/                -- 游戏内贴图
├── Fonts/
│   └── MiSans-Regular.ttf
├── Sounds/
└── Images/
```

引用时**不需要**加 `assets/` 前缀：

```
正确：backgroundImage = "Textures/UI/btn_primary.png"
错误：backgroundImage = "assets/Textures/UI/btn_primary.png"
```

### 4.5 常见切图尺寸建议

| 资源类型 | 建议尺寸 | 说明 |
|----------|----------|------|
| 游戏图标 | 128x128 / 256x256 | 正方形，PNG |
| 角色头像 | 64x64 / 128x128 | 正方形或圆形裁剪 |
| 按钮底图 | 宽度随意，高度 48~60 | 九宫格拉伸 |
| 面板背景 | 64x64 以上 | 九宫格拉伸 |
| 全屏背景 | 1920x1080 / 1280x720 | cover 模式 |
| 小图标 | 24x24 / 32x32 / 48x48 | 透明背景 PNG |

---

## 5. 主题与颜色

### 5.1 内置语义色

| 名称 | 颜色 | 用途 |
|------|------|------|
| `primary` | 蓝色 {59, 130, 246} | 主操作、强调 |
| `secondary` | 灰色 {100, 116, 139} | 次要操作 |
| `success` | 绿色 {34, 197, 94} | 成功、确认 |
| `error` | 红色 {239, 68, 68} | 错误、危险 |
| `warning` | 琥珀 {245, 158, 11} | 警告 |
| `text` | 深色 | 主文字 |
| `textSecondary` | 浅色 | 次要文字 |
| `background` | - | 应用背景 |
| `surface` | - | 卡片/面板表面 |
| `border` | - | 默认边框 |

### 5.2 语义间距

| 名称 | 值 (px) | 用途 |
|------|---------|------|
| `xs` | 4 | 紧凑间距 |
| `sm` | 8 | 小间距 |
| `md` | 16 | 标准间距 |
| `lg` | 24 | 大间距 |
| `xl` | 32 | 特大间距 |
| `xxl` | 48 | 超大间距 |

### 5.3 语义圆角

| 名称 | 值 (px) |
|------|---------|
| `none` | 0 |
| `sm` | 4 |
| `md` | 8 |
| `lg` | 12 |
| `xl` | 16 |

### 5.4 语义字号

| 名称 | 大小 (pt) | 用途 |
|------|-----------|------|
| `display` | 24 | 超大标题 |
| `headline` | 18 | 页面标题 |
| `title` | 15 | 区域标题 |
| `subtitle` | 14 | 副标题 |
| `bodyLarge` | 12 | 大正文 |
| `body` | 11 | 默认正文 |
| `bodySmall` | 10 | 小正文 |
| `small` | 9 | 辅助文字 |
| `caption` | 8 | 标注/脚注 |

### 5.5 颜色格式

所有颜色使用 RGBA 数组，值范围 0-255：

```
{255, 0, 0, 255}       -- 红色，完全不透明
{0, 0, 0, 128}         -- 黑色，50% 透明
{255, 255, 255, 0}     -- 完全透明
```

你在描述需求时也可以用更直观的写法，AI 会自动转换：
- 颜色名：红色、蓝色、深灰、金色
- Hex 值：#ff0000、#1a1a2e
- RGBA：rgba(255, 0, 0, 0.5)

---

## 6. 事件与交互

### 6.1 点击

```
onClick = function(self) ... end          -- 按钮、卡片等
```

### 6.2 值变化

```
onChange = function(self, value) ... end   -- 输入框、滑块、下拉框等
onChangeEnd = function(self, value) end   -- 滑块松手
onSubmit = function(self, value) end      -- 输入框按回车
```

### 6.3 指针事件（鼠标+触摸统一）

```
onPointerEnter / onPointerLeave          -- 悬停进出
onPointerDown / onPointerUp              -- 按下/抬起
onPointerMove                            -- 移动
```

### 6.4 手势

```
onTap / onDoubleTap                      -- 点击/双击
onLongPressStart / onLongPressEnd        -- 长按
onSwipe / onSwipeLeft / onSwipeRight     -- 滑动
onSwipeUp / onSwipeDown
onPanStart / onPanMove / onPanEnd        -- 拖拽
onPinchStart / onPinchMove / onPinchEnd  -- 双指缩放
```

### 6.5 焦点

```
onFocus / onBlur                         -- 获得/失去焦点（TextField 等）
```

### 6.6 指针事件控制

| pointerEvents 值 | 说明 |
|-------------------|------|
| `"auto"` | 默认，接收事件 |
| `"none"` | 事件穿透（Label 默认值） |
| `"box-none"` | 自身不接收，子控件可以 |
| `"box-only"` | 自身接收，子控件不接收 |

### 6.7 游戏与 UI 输入协调

```lua
if UI.IsPointerOverUI() then
    return  -- 指针在 UI 上，跳过游戏输入处理
end
```

---

## 7. 动画与过渡

### 7.1 属性过渡（Transition）

给控件加 `transition` 后，通过 `SetStyle()` 修改属性会自动平滑过渡：

```
transition = "all 0.3s easeOut"                                     -- 所有属性
transition = "opacity 0.2s easeInOut"                               -- 仅透明度
transition = "backgroundColor 0.8s easeInOut, scale 0.3s easeOut"   -- 多属性分别设置
```

**可过渡属性**：`opacity`, `scale`, `rotate`, `translateX`, `translateY`, `borderRadius`, `borderWidth`, `shadowBlur`, `backgroundColor`, `borderColor`, `shadowColor`, `fontColor`

**缓动函数**：`linear`, `easeIn`, `easeOut`, `easeInOut`, `easeInCubic`, `easeOutCubic`, `easeInExpo`, `easeOutExpo`, `easeInBack`, `easeOutBack`, `spring`

### 7.2 关键帧动画

```lua
widget:Animate({
    keyframes = {
        [0]   = { opacity = 0, translateY = 20 },
        [0.5] = { opacity = 1, translateY = 5 },
        [1]   = { opacity = 1, translateY = 0 },
    },
    duration = 0.5,
    easing = "easeOut",
    loop = true,               -- true=无限, 数字=循环次数
    direction = "alternate",   -- "normal"/"reverse"/"alternate"
    fillMode = "forwards",     -- 动画结束后保持最终状态
})
```

---

## 8. 需求描述规范

以下是向 AI 描述 UI 需求的几种格式，从简到详，可根据需要选择。

### 8.1 自然语言（最简单）

直接用文字说明：

```
做一个游戏主菜单：
- 全屏暗色背景
- 游戏标题居中，大号白色粗体
- 标题下方三个按钮纵向排列：开始游戏（蓝色）、设置（灰色）、退出（红色）
- 按钮宽度 200，间距 16
- 右上角显示版本号 v1.0.0，小号灰色字
```

### 8.2 结构化树形描述（推荐日常使用）

用缩进表示层级，标注控件类型和关键属性：

```
Panel (全屏, 背景 #1a1a2e, 居中排列)
├── Label "星际征途" (fontSize=32, 白色, bold)
├── Panel (纵向, gap=16, marginTop=40)
│   ├── Button "开始游戏" (variant=primary, width=220)
│   ├── Button "设置" (variant=secondary, width=220)
│   └── Button "退出" (variant=danger, width=220)
└── Label "v1.0.0" (position=absolute, top=20, right=20, 灰色, fontSize=12)
```

### 8.3 完整规格描述（复杂 UI 使用）

包含资源、切图、交互的完整描述：

```
=== 游戏 HUD ===

【屏幕方向】横屏
【配色方案】深色半透明 HUD，叠加在 3D 场景上
【分辨率适配】默认模式（DPR 自适应）

【资源清单】
- assets/Textures/UI/hp_bar_bg.png     血条背景框, 九宫格 {8,4,8,4}
- assets/Textures/UI/hp_bar_fill.png   血条填充, 九宫格 {4,2,4,2}
- assets/Textures/UI/coin.png          金币图标, 32x32, 透明背景
- assets/Textures/UI/avatar_frame.png  头像边框, 64x64, 透明背景

【布局结构】
Panel (全屏, pointerEvents="box-none", 不拦截游戏输入)
├── 左上区 (position=absolute, top=16, left=16)
│   ├── Row (gap=8, alignItems=center)
│   │   ├── Panel (width=48, height=48)
│   │   │   └── Avatar (src=角色头像, shape=circle, size=44)
│   │   │       外框用 avatar_frame.png
│   │   └── Column (gap=4)
│   │       ├── Label "玩家名" (fontSize=14, 白色, bold)
│   │       └── 血条 (width=120, height=12)
│   │           ├── 背景层：hp_bar_bg.png, sliced
│   │           └── 填充层：hp_bar_fill.png, sliced, 宽度按百分比
│   └── Row (gap=4, marginTop=8)
│       ├── 金币图标 (backgroundImage=coin.png, 24x24)
│       └── Label "12,345" (fontSize=14, 金色 #ffd700)
│
├── 顶部居中 (position=absolute, top=16, 水平居中)
│   └── Label "第 3-2 关" (fontSize=18, 白色, bold)
│
└── 右上区 (position=absolute, top=16, right=16)
    └── Button "⏸" (40x40, 圆角=20, 半透明黑色背景, 白色文字)
        点击 → 弹出暂停 Modal

【交互说明】
- 血条：实时更新宽度，低于 30% 变红色并闪烁
- 金币数：变化时有数字滚动动画
- 暂停按钮：hover 时放大 1.1 倍 (transition: scale 0.2s)
- 整个 HUD 不拦截游戏触摸输入 (pointerEvents=box-none)
```

### 8.4 参考图描述

直接发截图或参考图，配上文字说明：

```
参考这张截图，做一个类似的布局：
[发送截图]

调整点：
- 背景色改深一点
- 按钮换成圆角样式
- 顶部导航栏高度 60px
- 底部标签栏用 Tabs 控件
```

### 8.5 描述要素清单

无论用哪种格式，以下信息越完整，AI 实现越精确：

| 要素 | 说明 | 示例 |
|------|------|------|
| **屏幕方向** | 横屏/竖屏 | 横屏 |
| **整体布局** | 顶部/底部/侧边栏/居中/网格 | 顶部导航 + 中间内容 + 底部标签 |
| **控件类型** | 用什么控件（见速查表） | Button, Slider, Modal |
| **层级关系** | 谁包含谁 | Panel 里放 3 个 Button |
| **尺寸数值** | 宽高、间距、字号 | 按钮 width=200, gap=16, fontSize=14 |
| **颜色方案** | 具体颜色或语义色 | 主色 primary, 背景 #1a1a2e |
| **图片资源** | 路径 + 用途 + 是否九宫格 | hp_bar.png, 九宫格 {8,8,8,8} |
| **交互行为** | 点什么、做什么 | 点击开始 → 切换场景 |
| **动画效果** | 过渡/关键帧 | hover 放大, 出现时淡入 |
| **适配需求** | 是否有特殊适配 | 小屏自动换行 |

---

## 9. 常用布局模式

以下是常见的 UI 布局模式，可以直接引用名称告诉 AI "用 XX 模式"。

### 9.1 全屏三段式

```
┌──────────────────────┐
│      顶部导航栏       │  ← 固定高度
├──────────────────────┤
│                      │
│    中间内容区域       │  ← flexGrow=1, 可滚动
│                      │
├──────────────────────┤
│      底部操作栏       │  ← 固定高度
└──────────────────────┘
```

### 9.2 侧边栏布局

```
┌────────┬─────────────┐
│        │             │
│  侧边栏 │   主内容区   │
│        │             │
│        │             │
└────────┴─────────────┘
```

### 9.3 卡片网格

```
┌──────┐  ┌──────┐  ┌──────┐
│ Card │  │ Card │  │ Card │
└──────┘  └──────┘  └──────┘
┌──────┐  ┌──────┐  ┌──────┐
│ Card │  │ Card │  │ Card │
└──────┘  └──────┘  └──────┘
```
使用 `SimpleGrid { columns = 3, gap = 8 }`

### 9.4 游戏 HUD 叠加

```
┌──HP Bar──────────  ──Coins──┐
│                             │  ← position=absolute 各区域
│                             │
│       （3D 游戏场景）         │  ← pointerEvents=box-none
│                             │
│                             │
│  ──操控按钮──  ──技能按钮──   │
└─────────────────────────────┘
```

### 9.5 表单页

```
┌──────────────────────┐
│  标题                 │
├──────────────────────┤
│  标签                 │
│  [输入框            ] │
│                      │
│  标签                 │
│  [输入框            ] │
│                      │
│  标签                 │
│  [下拉选择器  ▾     ] │
│                      │
│  [☑ 复选框] 同意条款  │
│                      │
│  [    提交按钮    ]   │
└──────────────────────┘
```

### 9.6 标签页

```
┌──[标签1]──[标签2]──[标签3]──┐
├────────────────────────────┤
│                            │
│     对应标签页的内容         │
│                            │
└────────────────────────────┘
```
使用 `Tabs { variant = "line" / "enclosed" / "pills" }`

### 9.7 对话框/弹窗

```
┌─────────────────────────┐
│ 标题                  ✕ │
├─────────────────────────┤
│                         │
│  弹窗内容               │
│                         │
├─────────────────────────┤
│         [取消]  [确定]   │
└─────────────────────────┘
```
使用 `Modal`

---

## 10. 注意事项

### 10.1 必须做的

- **必须调用 `UI.SetRoot(root)`**，否则什么都不渲染
- **ScrollView 搭配 `flexGrow=1` 时必须加 `flexBasis=0`**
- **颜色必须包含 alpha 通道**：`{255, 0, 0, 255}` 而不是 `{255, 0, 0}`

### 10.2 常见坑

| 坑 | 原因 | 解决 |
|----|------|------|
| 子元素溢出容器 | Yoga 默认 `flexShrink=0` | 加 `flexShrink=1` |
| ScrollView 不滚动 | 没有确定高度 | 加 `flexBasis=0` 或设固定 `height` |
| 百分比宽度无效 | 父容器没有明确宽度 | 给父容器设 `width="100%"` |
| flexGrow 子元素高度为 0 | 父容器用了 `maxHeight` | 改用 `height` |
| Button 没有反应 | 可能被上层控件拦截了事件 | 检查父级 `pointerEvents` |

### 10.3 性能建议

- 长列表（100+ 项）使用 `VirtualList` 而不是 ScrollView + 大量子控件
- 避免每帧创建/销毁控件，用 `SetStyle` 更新
- `transition` 在不需要时不要设 `"all"`，指定具体属性更高效

---

*最后更新: 2026-03-26*
