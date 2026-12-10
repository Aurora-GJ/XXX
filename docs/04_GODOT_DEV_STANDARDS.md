# 《Drifting is all》Godot 4 开发规范与工程标准

> **适用范围**：`D:\GameDevelopment\Game1\DriftingIsAll\` 全部源码、场景、资源、文档与 AI 协作交付。  
> **引擎基准**：Godot `4.7.2.stable`（标准版 / Forward+ / Jolt 3D Physics / D3D12）。

---

## 1. 开发语言选型定案：**强类型 GDScript（Typed GDScript）**

### 1.1 为什么选择强类型 GDScript？
| 维度 | 强类型 GDScript（选定） | C#（Godot .NET 版） | C++（GDExtension） |
| :--- | :--- | :--- | :--- |
| **环境与 C 盘开销** | **零外部依赖**，与当前已装的 Godot 4.7.2 标准版 100% 匹配，C 盘 0 占用 | 需额外下载 .NET 版本引擎 + .NET SDK + 外部 IDE，占 C 盘且编译重载慢 | 需配 C++ 编译链，开发门槛极高 |
| **零基础与 AI 协作** | 语法极简类 Python，保存即热重载，**AI 编写与重构准确率最高** | 样板代码多、编译报错链路长，场景绑定摩擦高 | 不适合快速迭代玩法 |
| **性能表现** | 4~8 车控制逻辑耗时 `< 0.2ms/帧`，重计算全在 Jolt 原生 C++ 底层执行 | 仅在大规模纯脚本密集计算（如千人寻路）占优，本项目不需要 | 仅用于三方原生 SDK 桥接 |
| **Steam 联机/工坊** | 直接通过开源 `GodotSteam` 插件在 GDScript 中调用全部 Steamworks API | 同上 | — |

### 1.2 强类型 GDScript 强制编写守则
1. **所有变量、参数、返回值必须显式标注静态类型**（杜绝弱类型隐式 `Variant`）：
   ```gdscript
   class_name DriftController
   extends RefCounted

   var speed_mps: float = 0.0
   var slip_angle_deg: float = 0.0

   func step(dt: float, input_state: VehicleInput) -> void:
       ...
   ```
2. 禁止在 `_physics_process` / `_process` 热路径中每帧 `new` 大量临时对象或高频调用 `get_node()`（必须在 `@onready` 缓存节点引用）。
3. 导出给编辑器调参的数值统一使用 `@export` + `@export_group("...")` 分组。

---

## 2. 磁盘与工程目录结构规范

### 2.1 盘符与外部目录隔离（C 盘零污染红线）
- `D:\GameDevelopment\Godot\` —— Godot 4.7.2 便携版编辑器（含 `_sc_` 标识，`editor_data/` 与导出模板全留 D 盘）。
- `D:\GameDevelopment\Game1\` —— 本项目相关但**不直接进游戏包**的原始素材包、Blender 工程、参考图、剪辑素材。
- `D:\GameDevelopment\Game1\DriftingIsAll\` —— **Godot 游戏工程根目录（`res://`）**。
- **禁令**：严禁向 C 盘安装全局依赖、缓存或大型导出模板。

### 2.2 Godot 工程内部目录规范（`res://`）
采用 **“核心按层级解耦 + 内容按领域模块化”** 结构，杜绝单文件膨胀：

```text
res://
├── project.godot                  # 工程配置（120Hz 物理、Jolt 3D、Forward+）
├── docs/                          # 项目文档（严格遵守第 4 节命名规范）
│   ├── 00_INDEX.md
│   ├── 01_DESIGN_BIBLE.md
│   ├── 02_DRIFT_FEEL_AND_VEHICLE_SPEC.md
│   ├── 03_ITEMS_AND_PARTY_IDEAS_POOL.md
│   ├── 04_GODOT_DEV_STANDARDS.md
│   ├── 05_UX_CAMERA_TWEAK_AND_TELEMETRY_SPEC.md
│   ├── specs/                     # 单功能/里程碑规格书（SPEC_NN_xxx.md）
│   └── archive/                   # 验收报告与复盘归档（YYYY-MM-DD_xxx.md）
├── assets/                        # 外部导入的静态美术/音频/字体资源（仅放整理后的成品）
│   ├── models/                    # 优先 .glb（按来源或用途分子目录，如 vehicles/ props/）
│   ├── textures/                  # .png / .webp（PBR 贴图、粒子贴图、UI 图标）
│   ├── audio/                     # sfx/ (.wav) 与 bgm/ (.ogg)
│   ├── fonts/                     # .ttf / .otf（已确认免费商用字体）
│   ├── shaders/                   # 全局复用的 .gdshader 文件
│   └── licenses/                  # 第三方素材原始 LICENSE 文本备份
├── data/                          # 数据驱动配置文件（.tres / .json）
│   ├── handling/                  # 车辆手感预设（flow.tres / razor.tres / overdrive.tres）
│   ├── themes/                    # 视觉主题资源（sunny_coastal.tres / rain_night.tres 等）
│   ├── items/                     # 道具数值配置资源
│   └── tracks/                    # 赛道样条与规则 JSON
├── scenes/                        # 顶层可切换场景（关卡、棋盘、菜单、主入口）
│   ├── main.tscn                  # 应用主入口与场景切换器（异步加载）
│   ├── ui/                        # 主菜单、HUD、设置抽屉、调参面板场景
│   ├── tracks/                    # 正式赛道与试车场（drift_arena.tscn 等）
│   ├── party_games/               # 独立派对小游戏场景（sumo_island.tscn 等）
│   └── board/                     # 群岛巡回大棋盘场景
├── src/                           # 全部脚本与可复用预制体（按模块分包）
│   ├── core/                      # 【纯逻辑内核】严禁依赖 UI/音频/特效节点，便于联机与回归测试
│   │   ├── drift_config.gd        # 78 项锁定手感参数 Resource 定义
│   │   ├── drift_controller.gd    # 渐进起漂、曲率映射、反打与氮气纯逻辑内核
│   │   ├── vehicle_input.gd       # 统一输入结构（键盘/手柄/AI/网络通用）
│   │   └── event_bus.gd           # 全局弱耦合信号总线（Autoload）
│   ├── vehicle/                   # 车辆实体（RigidBody3D + 4 轮射线悬挂 + 视觉表现 + 场景）
│   ├── camera/                    # DriftCamera（追尾动态 FOV + 倒车防眩晕 + 360° 瞄准）
│   ├── modes/                     # 游戏模式基类与各竞技/派对模式逻辑
│   ├── items/                     # 物理整活道具与技能道具预制体/脚本
│   ├── bosses/                    # 巨型 Boss 骨架、AI 与防挤压击飞逻辑
│   ├── vfx/                       # 胎痕、胎烟、吻墙火花、溶解爆炸、顿帧管理器
│   ├── audio/                     # 引擎/胎啸音频控制与音效池
│   ├── net/                       # 多人联机同步（房主权威 + 客户端预测插值）
│   └── ui/                        # HUD、调参面板、设置抽屉控制脚本
└── tests/                         # 自动化回归测试脚本（手感基线、物理边界、切图测试）
```

---

## 3. 文件、场景、节点与代码命名规范

| 对象类型 | 命名风格 | 正例 | 反例 |
| :--- | :--- | :--- | :--- |
| **目录名** | `snake_case`（全英文无空格） | `party_games/`、`drift_arena/` | `Party Games/`、`测试场/` |
| **场景文件 (`.tscn`)** | `snake_case` | `drift_car.tscn`、`drift_arena.tscn` | `DriftCar.tscn`、`scene1.tscn` |
| **脚本文件 (`.gd`)** | `snake_case`（与同名场景对应） | `drift_car.gd`、`drift_camera.gd` | `DriftCar.gd`、`carScript.gd` |
| **资源文件 (`.tres`)** | `snake_case` | `preset_flow.tres`、`theme_rain_night.tres` | `FlowPreset.tres` |
| **美术/音频素材** | `snake_case` | `car_sport_red.glb`、`sfx_whip_snap.wav` | `Car (1) final.obj` |
| **场景树节点名** | `PascalCase` | `CameraPivot`、`WheelFL`、`SkidMarkLeft` | `node_1`、`cam`、`wheel_fl` |
| **类名 (`class_name`)** | `PascalCase` | `DriftController`、`VehicleDriftConfig` | `drift_controller` |
| **函数 / 变量 / 信号** | `snake_case`（信号用过去式） | `step_physics()`、`slip_angle_deg`、`drift_started` | `StepPhysics()`、`onDrift` |
| **常量 / 枚举名** | `SCREAMING_SNAKE_CASE` / `PascalCase` | `MAX_AIM_RANGE_M := 45.0`、`enum DriftState` | `maxAimRange` |
| **内部私有成员** | 前缀下划线 `_snake_case` | `_boost_timer`、`_update_suspension()` | `m_boostTimer` |

---

## 4. 文档命名与治理规范（严防旧项目文档混乱重演）

1. **核心常青文档（`docs/` 根目录）**：
   - 统一使用 `NN_UPPER_SNAKE_CASE.md`（两位数字编号 + 全大写英文）：
     - `00_INDEX.md`（总索引）
     - `01_DESIGN_BIBLE.md`（游戏设计总纲）
     - `02_DRIFT_FEEL_AND_VEHICLE_SPEC.md`（手感与车辆参数）
     - `03_ITEMS_AND_PARTY_IDEAS_POOL.md`（道具与创意库）
     - `04_GODOT_DEV_STANDARDS.md`（开发规范）
   - 规则变更直接原地更新对应常青文档，**严禁复制出 `V2 / V3 / 最终版 / 终极版`**。
2. **专项设计/施工规格书（`docs/specs/`）**：
   - 统一使用 `SPEC_NN_snake_case.md`（例：`SPEC_01_vertical_slice_drift.md`、`SPEC_02_sumo_party_mode.md`）。
   - 必须包含：目标范围、涉及文件路径、关键参数、验收标准。
3. **阶段复盘、体检与测试报告（`docs/archive/`）**：
   - 统一使用 `YYYY-MM-DD_snake_case.md`（例：`2026-12-10_vertical_slice_benchmark.md`）。
   - 所有一次性日志、截图对比、性能数据只放 `docs/archive/`，绝不留在 `docs/` 根目录。

---

## 5. 架构红线与质量验收门禁

1. **手感锁定红线**：`src/core/drift_controller.gd` 与 `data/handling/*.tres` 严格对齐 [02_DRIFT_FEEL_AND_VEHICLE_SPEC.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/02_DRIFT_FEEL_AND_VEHICLE_SPEC.md)；任何画面、特效、UI、道具改动不得偷偷篡改基础漂移手感。
2. **逻辑与表现解耦**：`src/core/` 禁止直接操作 UI、音频或特效节点，统一通过信号（Signal）或状态快照向外广播。
3. **联机先行原则**：所有车辆都通过统一的 `VehicleInput` 驱动（本地玩家 / AI / 远端网络玩家对称），严禁写死全局单人单例 `Global.player_car`。
4. **单文件规模控制**：单个 `.gd` 脚本原则上不超过 **400~500 行**；超过时按职责拆分为子节点组件（如悬挂组件、漂移组件、视觉弹簧组件、音频组件）。
5. **性能与切图验收线**：
   - **硬件基准**：本机 **NVIDIA RTX 3060 + 1920×1080**；
   - **帧率目标**：单车试跑与 8 车实战稳定 **≥ 100 FPS**（P99 帧耗时 ≤ 12ms）；
   - **切图速度**：使用 Godot 异步后台加载（`ResourceLoader.load_threaded_request`），常规场景切换目标 **≤ 1.0s**（无明显卡死白屏）。
6. **碰撞一致性**：所有可见的赛道护栏、建筑、树木、试车场地标必须配有对应静态/动态碰撞体（严禁穿模空气墙或无碰撞假物体）。

---

## 6. 外部素材引入与版权合规台账（沿用旧项目铁律）

### 6.1 引入四步铁律
1. **先核查协议**：必须确认支持免费商用（`CC0`、`MIT`、`CC-BY`），严禁引入 `NC`（非商用）或来源不明的素材。
2. **先向用户汇报确认**：未经确认不得直接放入工程或写入代码。
3. **格式规范**：3D 模型首选 `.glb`（禁止新增 `.obj`）；贴图 `.png`/`.webp`；短音效 `.wav`；BGM `.ogg`。
4. **立即登记台账**：确认采用后立刻登记到下表，并在 `assets/licenses/` 留存原始许可证，Steam 上架前逐条清零 Credits。

### 6.2 已登记素材合规台账
| 资源包名称 | 来源链接 | 格式与用途 | 协议与商用要求 | 上线前待办 |
| :--- | :--- | :--- | :--- | :--- |
| **Scifi Turrets by Zsky** | https://poly.pizza/bundle/Scifi-Turrets-zFn6sCt0U0 | `.glb` 低模，10 种统一画风车顶炮塔（`socket_roof`） | **`CC-BY`**（免费商用；需在 Credits 署名 `Zsky` / Poly Pizza） | `[ ]` 写入游戏 Credits |
| **Kenney Assets 系列** | https://kenney.nl/assets | `.glb` 车辆/环境/道具、UI 图标、粒子贴图、音效 | **`CC0`**（完全免费商用，免署名） | `[x]` 无额外要求 |
| **KayKit / Quaternius** | https://kaylousberg.itch.io/ / https://quaternius.com/ | `.glb` 低模卡通角色、动画、怪兽/Boss | **`CC0`**（免费版完全免费商用，免署名） | `[x]` 无额外要求 |
