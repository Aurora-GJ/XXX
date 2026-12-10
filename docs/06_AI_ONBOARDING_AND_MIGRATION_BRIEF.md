# 《Drifting is all》项目全景交接文档：引擎迁移、当前进度、开发理念与 AI 开发指南

> **文档用途**：本文档面向新接入的 AI 助手或协作者，用于在最短时间内完整建立对《Drifting is all》的上下文认知，涵盖**引擎更换动因、从 Three.js 到 Godot 4 的迁移历程、截至 2026-12-09 的真实代码进度、核心开发理念与硬性工程开发指南**。  
> **最后更新**：2026-12-09  
> **当前引擎**：Godot `4.7.2.stable`（标准版便携安装 / 强类型 GDScript / Forward+ D3D12 / Jolt 3D Physics 120Hz）  
> **当前工程根目录**：`D:\GameDevelopment\Game1\DriftingIsAll\`  
> **外部原始素材区**：`D:\GameDevelopment\Game1\`（不直接打包进游戏）  
> **旧版原型存档**：`D:\study_project\Games\DriftingIsAll\`（Three.js + TypeScript，已封存，仅作手感与设计参考）

---

## 0. 一分钟速览（TL;DR）

- **一句话定位**：**漂移即加速，漂移即操控，漂移即一切能量之源。** 一款以**多元风格化低多边形（Multi-Theme Stylized Low-Poly）**为视觉特征、以**反拟真街机爽漂（含高速倒车漂移）**为操控灵魂、融合**夸张物理整活道具 + 1~8 人友尽派对大棋盘与短局小游戏 + 巨型 Boss 战 + 荒诞轻喜剧剧情**的 **Steam 3D 多人漂移派对游戏**（核心标杆：**《渔力全开》物理整活 + 《揍击派对》多人友尽派对框架**）。
- **核心里程碑状态**：**里程碑 0（垂直切片）核心目标已全面达成并超前验证了模块化车体、1.62km 拼接赛道与解耦道具框架**；无头核心手感回归测试 **13/13 全部通过**。下一步将进入技术债收敛与**里程碑 1（最小派对闭环 + 联机底座）**。

---

## 1. 为什么更换引擎（Three.js/Web → Godot 4 + Jolt 3D）

项目早期在 `D:\study_project\Games\DriftingIsAll\` 使用 **Three.js + TypeScript** 完成了玩法原型与多轮实驾打磨，成功沉淀出 **2026-12-03 用户认可的锁定漂移手感基线（78 项参数）**、相机/瞄准逻辑与调参 UX。但在决定向 **Steam 商业级多人派对游戏** 推进时，正式决定整体迁移至 **Godot 4.7.2 + Jolt 3D Physics**：

| 维度 | 旧版 Three.js 原型瓶颈 | 新版 Godot 4.7.2 优势 |
| :--- | :--- | :--- |
| **3D 物理与整活上限** | Web 物理引擎与手写碰撞难以低成本稳定支撑 8 车高速互撞、鱼叉物理弹簧关节、可飞脱车身零件/残骸、巨型 Boss 复合刚体与防挤压 | 原生集成 **Jolt 3D Physics**（C++ 底层、CCD 连续碰撞检测、`120Hz` 物理步进 + 引擎级物理插值），轻松驾驭夸张物理交互 |
| **画面与打击感管线** | 深度软粒子、动态阴影、体积烟雾、溶解爆炸与多主题后处理在 WebGL 中维护与调优成本高 | **Forward+ (D3D12)** 原生支持 ACES Tonemap、深度软化（Proximity Fade）、`GPUParticles3D`、自定义 `.gdshader`，在 RTX 3060 1080p 下可稳跑 `≥ 100 FPS` |
| **多图高频切换体验** | 派对大棋盘 ↔ 多个 2~3 分钟 3D 小游戏频繁切换时，Web 资源加载与内存回收易卡顿 | 原生 `ResourceLoader.load_threaded_request` 异步后台加载与场景树管理，目标切图耗时 **≤ 1.0s** |
| **Steam 发行与联机** | 浏览器壳打包（Electron 等）体积大、性能损耗高，对接 Steamworks 繁琐 | 原生桌面端轻量导出；直接通过开源 `GodotSteam` 插件在 GDScript 中调用 Steam P2P 联机、成就与创意工坊（UGC） |
| **开发效率与 C 盘约束** | 依赖链复杂，节点与文档容易散落失控 | 便携版 Godot（含 `_sc_` 标识，**C 盘零占用**）+ **强类型 GDScript**（零外部 SDK、保存即热重载、AI 编写与重构准确率最高） |

---

## 2. 迁移过程与演进记录（Migration Process）

本次迁移遵循 **“完整承接已验证的设计灵魂与锁定数值，彻底重写原生工程架构”** 的策略，绝不把旧版 Three.js 的代码债和文档混乱带入新工程。

### 阶段 1：环境隔离与文档体系重构
1. **磁盘与环境规范化**：Godot `4.7.2.stable` 便携版部署于 `D:\GameDevelopment\Godot\`，工程建于 `D:\GameDevelopment\Game1\DriftingIsAll\`，严守 **C 盘零污染红线**。
2. **核心常青文档重建**：将旧版零散的 GDD、优化笔记、手感基线文档系统性梳理为 `docs/00_INDEX.md` ~ `docs/05_UX_CAMERA_TWEAK_AND_TELEMETRY_SPEC.md`，确立 `NN_UPPER_SNAKE_CASE.md` 的文档治理规范。
3. **底层物理配置对齐**：在 `project.godot` 中锁定 `physics_ticks_per_second = 120`、`physics_engine = "Jolt Physics"`、`physics_interpolation = true`，配置 4 层物理碰撞层（Layer 1 `track`、Layer 2 `wall`、Layer 3 `vehicle`、Layer 4 `dynamic_prop`）与完整默认键位映射。

### 阶段 2：120Hz 锁定漂移内核 1:1 移植与无头验证
1. **纯逻辑内核解耦**：将旧版 78 项参数与漂移状态机完整移植为 `src/core/drift_config.gd`（`VehicleDriftConfig`）、`src/core/drift_controller.gd`（`DriftController`）和 `src/core/vehicle_input.gd`（`VehicleInput`），完全不依赖 UI/特效/音频节点。
2. **自研刚体车辆方案（弃用 `VehicleBody3D`）**：基于 `RigidBody3D`（开启 CCD）+ 4 根 `RayCast3D` 射线悬挂 + 街机侧向力补足，严格复刻路径偏航与车身侧滑解耦、曲率映射 $R(\beta) \in [26\text{m}, 600\text{m}]$、反打微调与无缝左右反甩不断漂、收漂氮气累加、刹车立刻断氮等全部锁定手感。
3. **建立无头回归测试**：编写 `tests/test_drift_controller.gd`，可通过 Godot 命令行直接无头运行验证核心手感红线。

### 阶段 3：从试车场切片演进至模块化车身、拼接赛道与解耦道具系统
1. **试车场 + 1.62km 拼接赛道**：在 `drift_arena.gd` 落地 `460×460m` 晴空地中海风格试车场（混凝土分块贴图、30m/75m 训练与 Boss 巡逻环、零摩擦护栏、带碰撞地标塔、可撞飞动态锥桶），并构建 `proving_track_builder.gd`，从北墙绿门无缝延伸出一条 ~1.62km 的 Catmull-Rom 连续漂移测试赛道（含高速弧弯、抬升 180° 发卡弯、下坡 S 弯、红白路肩、起终点计时门）。
2. **模块化可破坏肌肉车**：引入低模 `.glb` 肌肉车（`assets/models/vehicles/car_muscle_gray.glb`），配合 `src/vehicle/chassis_rig.gd` 打造内嵌式 Mad-Max 风格管状防滚架底盘与 **12 个标准化 Hardpoint 挂点**（含 `socket_roof`、`socket_front_bumper`、`socket_door_left/right` 等），实现撞击局部钣金凹陷形变、厚板视觉加固、零件受击飞脱与 `K` 键手动试掉零件。
3. **360° 无死角瞄准相机**：`src/camera/drift_camera.gd` 实现以车为锚追尾视角、弹簧臂防穿墙、倒车防眩晕，以及右键进入的 **360° 自由轨道 + 屏幕中心射线瞄准**（自动读取当前挂载道具的射程与 FOV 配置，超出射程时落点钳制在地面射程环边界）。
4. **完全解耦的道具框架与首个高规格道具**：抽象 `src/items/vehicle_item_base.gd`，每个道具自带参数字典、Buff 乘加层（`set_buff_multiplier` / `set_buff_additive`）、TweakPanel 参数 Schema、瞄准相机配置与 HUD 状态接口；基于此落地首个招牌原型道具 **巨型攻城炮**（`giant_cannon.gd` + `giant_cannon_vfx.gd`，含铸铁炮管/制退器/弹簧后坐/装填机械动画、车身后坐力与侧滑微扰、抛物线弹道预览、多阶段风格化爆炸与弹坑 VFX）。
5. **UX、遥测与音效骨架**：落地实时 HUD（`hud.gd`）、右侧半透明数据驱动调参抽屉（`tweak_panel.gd`，按 `Tab` 开关，自动为每件挂载道具动态生成独立页签，支持 `user://custom_default_config.json` 持久化）、`F3` 实时遥测面板（`telemetry_overlay.gd`）及程序化音效骨架（`vehicle_audio.gd` / `impact_audio.gd`）。

---

## 3. 当前进度总览（截至 2026-12-09）

### 3.1 代码模块现状清单

| 模块路径 | 行数 | 类名 | 当前职责与完成度 |
| :--- | :---: | :--- | :--- |
| [drift_config.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/core/drift_config.gd) | 231 | `VehicleDriftConfig` | **已完成**：78 项锁定参数 + 个人默认 JSON 读写校验 |
| [drift_controller.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/core/drift_controller.gd) | 457 | `DriftController` | **已完成**：120Hz 纯逻辑漂移状态机、渐进建角、曲率映射、无缝反甩、FLUX 与三段氮气、刹车断氮 |
| [vehicle_input.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/core/vehicle_input.gd) | 28 | `VehicleInput` | **已完成**：玩家 / AI / 网络对称的统一输入结构 |
| [drift_car.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/vehicle/drift_car.gd) | 1415 | `DriftCar` | **已完成（待拆分）**：Jolt 刚体 + 4 轮射线悬挂 + GLB 肌肉车装配 + 撞击凹陷与零件飞脱 + 胎烟/胎痕/尾焰/火花 + 道具挂载 |
| [chassis_rig.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/vehicle/chassis_rig.gd) | 669 | `ModularChassisRig` | **已完成（待拆分）**：低模管状防滚架底盘核心、V8/座椅/刹车盘内构、12 个标准化 Hardpoint 挂点与部件血量/形变管理 |
| [drift_camera.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/camera/drift_camera.gd) | 368 | `DriftCamera` | **已完成**：车体锚定追尾、动态 FOV、防穿墙弹簧臂、倒车防眩晕、360° 屏幕中心射线瞄准与射程圈/落点指示 |
| [vehicle_item_base.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/items/vehicle_item_base.gd) | 106 | `VehicleItemBase` | **已完成**：高解耦道具基类（参数、Buff 乘加层、Tweak Schema、Aim Profile、HUD Status） |
| [giant_cannon.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/items/giant_cannon.gd) | 1177 | `GiantCannonItem` | **已完成（待拆分）**：车顶巨型攻城炮（低模机械炮体、后坐力/装填动画、机身散热灯、抛物线瞄准线、开火物理后坐） |
| [giant_cannon_vfx.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/items/giant_cannon_vfx.gd) | 937 | `GiantCannonVfx` | **已完成（待拆分）**：超热炮弹、马赫锥、多阶段爆炸（火球簇、冲击波、蘑菇云、18 块弹跳碎块、72 火花、持久焦黑弹坑） |
| [drift_arena.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/tracks/drift_arena.gd) | 281 | `DriftArena` | **已完成**：460×460m 晴空试车场主场景（光照、地面、护栏、地标、可撞锥桶、车辆/相机/UI 装配） |
| [proving_track_builder.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/tracks/proving_track_builder.gd) | 395 | `ProvingTrackBuilder` | **已完成**：无缝接入试车场北墙的 ~1.62km Catmull-Rom 漂移赛道与起终点计时系统 |
| [hud.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/ui/hud.gd) | 231 | `ArcadeHud` | **已完成**：车速、档位、滑移角、漂移档位、FLUX 槽、FPS、赛道计时、动态道具状态条与按键提示 |
| [tweak_panel.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/ui/tweak_panel.gd) | 417 | `TweakPanel` | **已完成**：`Tab` 右侧半透明抽屉、白话分层调参、为挂载道具自动生成页签、个人默认保存/恢复/重置/导出 JSON |
| [telemetry_overlay.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/ui/telemetry_overlay.gd) | 81 | `TelemetryOverlay` | **已完成**：`F3` 右上角避让停靠遥测面板（运动、悬架、漂移、物理耗时、相机状态、事件流） |
| [vehicle_audio.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/audio/vehicle_audio.gd) | 251 | `VehicleAudio` | **占位骨架（默认静音）**：程序化 V8/胎啸/氮气合成音，`synth_audio_enabled = false`，待接入真实 CC0 音频 |
| [impact_audio.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/src/audio/impact_audio.gd) | 165 | `ProceduralImpactAudio` | **占位骨架（默认静音）**：6 声道撞击/擦墙/零件掉落合成音，`synth_audio_enabled = false`，待接入真实 CC0 音频 |
| [test_drift_controller.gd](file:///D:/GameDevelopment/Game1/DriftingIsAll/tests/test_drift_controller.gd) | 154 | SceneTree Test | **已验证（13/13 PASS）**：核心手感与道具 Buff 乘区无头回归测试 |

### 3.2 当前已知技术债与待收敛项（接手 AI 必看）
1. **单文件行数超标**：`drift_car.gd`（1415 行）、`giant_cannon.gd`（1177 行）、`giant_cannon_vfx.gd`（937 行）、`chassis_rig.gd`（669 行）已超出规范建议的 `400~500 行` 上限。后续新增功能前，建议逐步将车辆的**视觉特效/胎痕、损伤形变、道具模型构建**拆分为独立子节点组件。
2. **音频资源待替换**：`vehicle_audio.gd` 与 `impact_audio.gd` 为免素材验证写的 PCM 合成器，目前默认关闭（`synth_audio_enabled = false`），后续需引入合规 CC0 `.wav`/`.ogg` 音频资源。
3. **数据与场景资产化**：`data/handling/*.tres`、`data/themes/*.tres`、`src/core/event_bus.gd` 与 `scenes/main.tscn` 异步切图管理器尚未落地，当前以代码程序化组装 `drift_arena.tscn` 为主；进入多图与派对模式时需补齐。
4. **未开工的大系统**：多人联机同步（`src/net/`）、游戏模式框架（`src/modes/`）、派对大棋盘（`scenes/board/`）、巨型 Boss（`src/bosses/`）以及其余物理/技能道具（鱼叉、磁力钩、炸药桶、甩尾重击等）。

### 3.3 后续分阶段路线图
- **里程碑 1（最小派对闭环）**：极简 3D 棋盘（10~15 格）+ 2 个 3D 派对小游戏（漂移抢分 + 孤岛相扑）+ 本地/局域网多车联机底座 + `≤ 1.0s` 异步切图管理器。
- **里程碑 2（核心道具与正式赛道）**：接入鱼叉钩爪、连锁炸药桶、磁力牵引钩、甩尾拍击等物理整活道具 + 首条正式海滨赛道（`azure_coast_loop`）+ 真实 CC0 音效。
- **里程碑 3（Boss 战与多主题视觉）**：行走公寓 / 机械帝王蟹 Boss（复合胶囊碰撞 + 0.5s 防挤压击飞保护）+ 雨夜/霓虹/雪山 `VisualTheme.tres` 主题包。
- **里程碑 4（剧情、工坊与 Steam 发布）**：荒诞轻喜剧序章 + JSON 地图编辑器 + `GodotSteam` 联机/成就/创意工坊。

---

## 4. 核心开发理念（Development Philosophy）

### 4.1 反拟真“爽漂”五大设计信条
1. **零门槛可控起漂**：默认 `hold_to_drift = false`（点按 `Space` 开启不超时的起漂窗口，无需长按），配合 `A/D` 从 `7.5°` 渐进建角，绝不在起漂第一帧甩死车头；松键柔和扩线回正。
2. **漂移永不减速，越漂越快**：漂移低阻力高保速并持续积攒 `FLUX` 能量槽，左右无缝反甩（Whip-Snap）和收漂出弯直接给予可累加的强力推背爆发。
3. **前进与倒车皆可爽漂**：`S` 减速至 0 后无缝切入高速倒车，倒车同样支持高角度顺滑漂移、180° 倒车入弯与 360° 旋风特技（且屏幕相对转向符合直觉）。
4. **贴墙高回报 + 擦墙宽容**：车尾距外墙 `< 1.8m` 触发“吻墙”火花与 `×2.5` 充能；轻度擦墙自动沿墙滑行保速不断连，单向阻尼只拦“继续往墙里扎”的偏航、100% 放行拉回赛道的回正力矩。
5. **漂移即万能接口**：同一套漂移内核统一输出 `DriftEnergy`（能量）、`DriftTrail`（胎痕）、`DriftArc`（弧线姿态），驱动竞速、对抗、涂色、相扑与 Boss 战。

### 4.2 美学与打击感（Game Juice）理念
- **多元低模，风格统一优于堆面数**：不卷写实高精度建模，优先采用统一低模画风（Kenney / KayKit / Quaternius 等 CC0/CC-BY 资源）+ 干净光照，不同地图/模式通过 `VisualTheme` 切换截然不同的视觉主题（晴空海岸、雨夜高架、霓虹都市、雪山夜道、赛博网格、超现实几何）。
- **打击感四件套**：重击顿帧（Hitstop `0.05~0.08s`）+ 低模膨胀球体簇/溶解爆炸与深度软粒子 + 发光丝带拖尾 + 克制的定向冲击震屏（常规吻墙/压路肩绝不持续抖屏）。

### 4.3 工程架构与 UX 理念
- **纯逻辑内核解耦**：`src/core/` 严禁直接操作 UI、音频或特效节点，全部通过状态快照或信号通信。
- **高内聚数据驱动扩展**：以 `VehicleItemBase` 为标杆——新道具/新模块只需继承基类并声明自身参数 Schema、瞄准配置与 HUD 状态，即可零耦合接入 `TweakPanel`、`DriftCamera` 与 `ArcadeHud`，且原生预留 `Buff` 乘加接口服务未来派对道具/词条系统。
- **联机先行**：所有车辆统一由 `VehicleInput` 驱动（本地玩家 / AI / 远端网络玩家完全对称），严禁写死全局单人单例。
- **以人为本的调参与防误触**：调参面板坚持“常用手感大白话默认展示 + 高级物理折叠 + 个人默认持久化 + 右侧半透明不挡车实时预览”；默认关闭 `S` 键 180° 强制掉头，踩 `S` 刹车立即切断当前氮气防冲墙。
- **双轨验收铁律**：自动化无头回归测试守底线 + **真人实际试驾为最终裁判**，AI 绝不可仅凭无头日志宣称“手感完美”。

---

## 5. AI 协作与开发指南（Development Guide）

### 5.1 新 AI 接手阅读顺序
1. 先通读本文档（建立全局认知）。
2. 改操控/车辆/物理前，必读 [02_DRIFT_FEEL_AND_VEHICLE_SPEC.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/02_DRIFT_FEEL_AND_VEHICLE_SPEC.md)。
3. 改相机/UI/调参/遥测前，必读 [05_UX_CAMERA_TWEAK_AND_TELEMETRY_SPEC.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/05_UX_CAMERA_TWEAK_AND_TELEMETRY_SPEC.md)。
4. 做新道具/派对模式/Boss 前，必读 [01_DESIGN_BIBLE.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/01_DESIGN_BIBLE.md) 与 [03_ITEMS_AND_PARTY_IDEAS_POOL.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/03_ITEMS_AND_PARTY_IDEAS_POOL.md)。
5. 写任何代码、建目录、引素材或写文档前，严守 [04_GODOT_DEV_STANDARDS.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/04_GODOT_DEV_STANDARDS.md)。

### 5.2 编码与命名铁律
- **强类型 GDScript**：所有变量、函数参数、返回值**必须显式标注静态类型**（杜绝隐式 `Variant`）；热路径（`_physics_process` / `_process`）禁止每帧大量 `new` 临时对象或高频 `get_node()`。
- **命名规范速查**：
  - 目录 / `.tscn` / `.gd` / `.tres` / 美术音频文件：`snake_case`（全英文无空格）
  - 场景树节点名 / `class_name` / 枚举名：`PascalCase`
  - 函数 / 变量 / 信号：`snake_case`（信号用过去式，如 `drift_started`、`impact_occurred`）
  - 常量：`SCREAMING_SNAKE_CASE`；内部私有成员：`_snake_case`
- **文档治理**：`docs/` 根目录仅放 `00_`~`09_` 核心常青文档，禁止新建 `V2/V3/最终版` 或带日期临时文件；专项规格书放 `docs/specs/SPEC_NN_topic.md`，阶段报告与测试归档放 `docs/archive/YYYY-MM-DD_topic.md`。

### 5.3 绝对不可触碰的工程红线
1. **手感锁定红线**：严禁在画面/UI/道具改动中顺手修改 `VehicleDriftConfig` 默认基线参数或 `120Hz` 物理步进；任何触及 `src/core/` 或车辆物理的改动，完成后必须跑通无头测试。
2. **禁止使用 `VehicleBody3D`**：必须保持 `RigidBody3D + 4×RayCast3D + 街机侧向力补足` 架构。
3. **禁止污染 C 盘**：所有工具、导出模板、素材与缓存均留在 `D:\GameDevelopment\`。
4. **版权合规四步铁律**：引入任何外部模型/音频/贴图/字体前，必须核查免费商用协议（`CC0`/`MIT`/`CC-BY`，严禁 `NC`）→ 汇报用户确认 → 使用 `.glb`/`.png`/`.webp`/`.wav`/`.ogg` 格式 → 登记至 `docs/04_GODOT_DEV_STANDARDS.md` 台账并在 `assets/licenses/` 备份许可证。
5. **碰撞一致性**：所有可见护栏、建筑、地标、赛道必须配有真实碰撞体，严禁空气墙或无碰撞穿模假物体。

### 5.4 常用开发与验证命令（Windows PowerShell 5.1）

```powershell
# 1. 运行核心手感与道具无头回归测试（每次改物理/核心逻辑必跑）
& "D:\GameDevelopment\Godot\Godot_v4.7.2-stable_win64_console.exe" `
  --headless `
  --path "D:\GameDevelopment\Game1\DriftingIsAll" `
  --script res://tests/test_drift_controller.gd

# 2. 直接启动游戏主场景试驾（drift_arena.tscn）
& "D:\GameDevelopment\Godot\Godot_v4.7.2-stable_win64_console.exe" `
  --path "D:\GameDevelopment\Game1\DriftingIsAll"
```

### 5.5 物理碰撞层与当前默认键位速查

| 物理层 | 名称 | 位掩码值 | 用途 |
| :---: | :--- | :---: | :--- |
| Layer 1 | `track` | `1` | 地面、赛道、坡道、路肩 |
| Layer 2 | `wall` | `2` | 护栏、围墙、建筑、静态地标 |
| Layer 3 | `vehicle` | `4` | 玩家与 AI 车辆刚体 |
| Layer 4 | `dynamic_prop` | `8` | 锥桶、飞脱零件、可动物件、炸药桶 |

- **默认试驾操作**：`W/S` 油门/刹车倒车（`S` 立即断氮）｜`A/D` 转向与塑形侧滑角｜`Space` 点按起漂/收漂｜`Shift` 手动氮气｜`右键` 360° 自由瞄准｜`Q` 装卸车顶大炮｜`E` 或瞄准时`左键` 开炮｜`K` 手动测试零件飞脱｜`R` 快速复位｜`Tab` 打开实时调参抽屉｜`F3` 切换实时遥测面板｜直冲试车场北墙绿门进入 1.62km 计时赛道。
