# 项目交接与当前状态

> 面向接手项目的协作者。状态、脚本行数和测试结果最后核对于 2026-12-12。源码、`.tscn` 场景与 `project.godot` 是实现事实的最终依据。

## 项目概况

《Drifting is all》是以街机漂移和物理互动为核心的 3D 游戏项目。当前仓库是一个单人 Godot 试玩版，包括两张地图、计时赛道、模块化车辆、巨型攻城炮、标题与选图菜单、完整设置菜单、无人机视角和开发调参工具。多人、派对棋盘、独立小游戏、Boss、Steam 联机和创意工坊都尚未实现，但输入层与玩法模式层已经预留接口。

技术基线为 Godot 4.7.2 stable、强类型 GDScript、Forward+、Jolt 3D Physics 和 120 Hz 物理步进。

项目决定使用单一车辆手感配置，不制作 Flow、Razor、Overdrive 三套预设。漂移公式与默认数值于 2026-12-03 锁定。车模型由用户自行制作。

## 启动流程

1. `project.godot` 启动 `scenes/main.tscn`。`InputManager`（`InputHub`）读取 `user://user_settings.json` 并恢复语言、显示、画质、音量和键位。`GameAudioManager` 按需加载标题音乐和 UI 点击音效。缺少文件时静音，无头模式不创建播放器。
2. `GameManager` 从 `data/maps/map_registry.tres` 取默认地图，后台加载到 `WorldRoot`，期间显示加载页。
3. 地图场景（继承 `ArenaBase`）的静态内容已保存在 `.tscn` 中。运行时在 `Spawns/PlayerSpawn` 生成玩家车，在直属 Marker3D 标记带 `spawn_role = &"target_car"` 时生成靶车，并登记 `DynamicProps/` 下的刚体用于复位。
4. 地图就绪后 `GameManager` 把 HUD 绑定到玩家车。调参面板和遥测仅在 Debug 运行时创建。无头模式直接进入游玩状态，便于自动烟测。

## 地图

| `map_id` | 菜单名称 | 场景 | 内容 |
| --- | --- | --- | --- |
| `drift_arena` | 原试车场 | `scenes/tracks/drift_arena.tscn` | 460 × 460 m 混凝土试车场，北侧接约 1.62 km 计时赛道，含训练环、动态锥桶、4 辆靶车和方块金字塔，共 44 个动态刚体。 |
| `frozen_drift_arena` | 雪地漂移场 | `scenes/tracks/frozen_drift_arena.tscn` | 约 640 × 600 m 冰崖陨坑雪原，含中央信标塔、洼地、高台和 206 个可撞木箱、油桶、路锥，无计时赛道。 |

地图新增靶车出生点时，需要在 Marker3D 设置 `spawn_role = &"target_car"`。其他未标注角色的 Marker3D 会被忽略，因此可在 `Spawns/` 放置编辑器参考标记。

车辆烘焙使用 `data/vehicles/muscle_car/model_definition.tres`。资源保存 GLB 场景路径、车轮部件、玻璃/尾灯/强调色部件和损伤 socket 对照。它将当前车模的分件映射移入资源。新车型仍须兼容预制体的四轮节点、挂点、碰撞盒与视觉节点契约。

## 模块清单

| 模块 | 脚本 | 行数 | 职责 |
| --- | --- | --- | --- |
| 流程 | `core/game_manager.gd` | 329 | 主状态机、带单请求锁和失败回收的后台地图加载、UI 托管、暂停与玩法模式。 |
| 流程 | `core/arena_base.gd` | 168 | 地图契约、按 spawn_role 标记生成靶车与相机、剔除已释放物体的全场复位、无人机切换。 |
| 流程 | `core/game_mode_base.gd` | 44 | 玩法模式基类，当前为自由练习。 |
| 流程 | `core/map_definition.gd` / `map_registry.gd` | 36 / 15 | 地图描述资源、双语本地化字段读取与注册表。 |
| 流程 | `core/hitstop.gd` | 54 | 按请求所有者合并顿帧、独立释放请求与 `Engine.time_scale` 兜底恢复。 |
| 核心 | `core/drift_config.gd` | 247 | 车辆参数、调参 schema、出厂资源与个人默认读写。 |
| 核心 | `core/drift_controller.gd` | 457 | 120 Hz 漂移状态机、曲率、反甩、FLUX 和氮气结算。 |
| 输入 | `core/vehicle_input.gd` | 51 | 单帧输入数据，含油门、刹车、转向、按键边沿与清空接口。 |
| 输入 | `core/vehicle_input_provider.gd` / `local_player_input_provider.gd` | 22 / 70 | 输入来源接口与本地键鼠手柄实现。 |
| 输入 | `core/input_manager.gd` | 767 | 输入动作、改键、设备识别、语言切换、显示 / 画质 / 音量设置与存档迁移。 |
| 车辆资源 | `vehicle/vehicle_model_definition.gd` | 13 | GLB 场景路径、分件类别、轮子索引和损伤 socket 对照。 |
| 车辆 | `vehicle/drift_car.gd` | 789 | 刚体、悬挂、驱动转向、吻墙、可禁用的对局输入、道具挂载/卸载生命周期、伤害接口。 |
| 车辆 | `vehicle/vehicle_visuals.gd` | 89 | 车轮转向与自转、保留场景休息姿态的车身姿态弹簧、尾灯与尾焰。 |
| 车辆 | `vehicle/vehicle_vfx.gd` | 284 | 胎烟、火花、受损冒烟、环形缓冲胎痕。 |
| 车辆 | `vehicle/chassis_rig.gd` | 386 | 车壳部件、挂点、耐久、预算队列凹陷与掉件。 |
| 相机 | `camera/drift_camera.gd` | 389 | 追尾相机、碰撞避让、瞄准镜头、准星与射程环。 |
| 相机 | `camera/drone_camera.gd` | 164 | 读取当前活动手柄的自由飞行无人机视角。 |
| 道具 | `items/vehicle_item_base.gd` | 121 | 道具参数、Buff、调参 schema、装备/卸载/复位钩子、瞄准与 HUD 状态接口。 |
| 道具 | `items/giant_cannon.gd` | 308 | 巨炮装填、瞄准、发射、休息挂载姿态、卸载顿帧与特效池清理。 |
| 道具 | `items/giant_cannon_visuals.gd` | 368 | 炮体动画、后坐与装填表现。 |
| 道具 | `items/giant_cannon_vfx.gd` | 1048 | 炮弹、弹道、爆炸、冲击波、弹坑，带对象池与共享资源。 |
| 赛道 | `tracks/drift_arena.gd` / `frozen_drift_arena.gd` | 17 / 12 | 两张地图的运行时入口。 |
| 赛道 | `tracks/proving_track_timer.gd` | 60 | 计时门触发与圈速记录。 |
| UI | `ui/menu_system.gd` | 1283 | 标题、选图、暂停、设置、改键、语言切换、倒计时提示和对局结果页。 |
| UI | `ui/loading_overlay.gd` | 141 | 可响应语言切换的地图加载页。 |
| UI | `ui/hud.gd` | 284 | 双语车速、漂移、FLUX、道具状态、按键提示与赛道时间。 |
| UI | `ui/tweak_panel.gd` / `telemetry_overlay.gd` | 446 / 92 | 开发版的调参面板与遥测叠层。 |
| 音频 | `audio/game_audio.gd` | 58 | SFX、Music、UI 槽位加载与循环设置。 |
| 音频 | `audio/game_audio_manager.gd` | 71 | 标题页背景音乐和按钮点击音效，均可无素材运行。 |
| 音频 | `audio/vehicle_audio.gd` / `impact_audio.gd` | 289 / 191 | 车辆与撞击音效，走 SFX 总线，占位合成音默认关闭。 |

场景构建器在 `tools/builders/`，只在重新烘焙时使用，不进入导出包。

## 当前验证（2026-12-12）

以下九个回归测试与三项 600 帧场景烟测均在 2026-12-12 完成本轮执行，九项回归共 177 条成功断言，所有进程退出码均为 0。原始日志保存在 `build/validation/`。

| 检查 | 结果 |
| --- | --- |
| `tests/test_drift_controller.gd` | 15 项断言通过，退出码 0。 |
| `tests/test_settings_migration.gd` | 46 项断言全部通过，覆盖旧版迁移、损坏字段、未来版本字段保留、非法键位、左键备用开炮冲突、语言字段校验与往返保存。 |
| `tests/test_game_mode_flow.gd` | 46 项成功断言通过，覆盖倒计时/结算控制锁定、结果操作、Debug UI、双地图释放、并发切图锁、坏 Arena 回收、旧玩法模式信号断开及已释放物体的复位登记表清理。 |
| `tests/test_collision_dent_budget.gd` | 8 项成功断言通过。8 车迎面碰撞保留伤害和掉件，延迟凹陷任务在预算内完成并排空。本轮碰撞帧约 1.85 ms，损伤逻辑总耗时约 0.59 ms，其中凹陷入队总耗时约 0.25 ms。 |
| `tests/test_audio_slots.gd` | 11 项断言通过，验证总线、缺失素材静音、UI 按钮连接去重和无头模式不创建播放器。 |
| `tests/test_vehicle_input_provider.gd` | 8 项成功断言通过，验证非本地车辆接收自定义 provider 输入、输入锁定恢复，以及车辆释放时清除车壳碎片。 |
| `tests/test_giant_cannon_vfx_lifecycle.gd` | 17 项成功断言通过，验证爆炸球查询、挂点重复/占用保护、特效池容量及卸载/重挂资源清理、多所有者顿帧合并和独立释放。 |
| `tests/test_localization.gd` | 23 项断言通过，检查中英翻译资源、语言切换/持久化、菜单/地图/HUD/加载和改键弹窗实时刷新、快速连切及标题状态回归。 |
| `tests/test_scene_edit_rest_pose.gd` | 3 项成功断言通过，验证运行时车壳姿态与炮体装备动画保留场景人工设置的休息变换。 |
| 9 个回归测试及场景烟测 | 2026-12-12 本轮检查退出码均为 0。流程回归对 `broken_test_map` 故意触发加载失败，并确认关闭覆盖层、释放请求和坏 Arena。正常场景烟测仅有 Windows 根证书读取的环境输出。 |
| `main.tscn`、`drift_arena.tscn`、`frozen_drift_arena.tscn` 无头各 600 帧 | 2026-12-12 本轮退出码均为 0，无脚本报错。 |
| `test_game_mode_flow.gd` 内地图切换 | 两地图来回切换后旧场景弱引用失效，WorldRoot 每次只保留一张地图，靶车数量符合标记角色。 |
| 窗口模式设置实测 | 既有实测确认 4 条总线、SFX 路由、音量与静音、三档画质、1280×720 窗口与 60 FPS 上限。最新变更后的完整窗口人工走查尚未执行。 |
| 导出资源包 | 2026-12-12 最终 PCK 共 156 个文件，大小为 21,811,000 bytes，约 21.81 MB / 20.80 MiB。其中 `project.binary` 为 12,523 bytes，未包含 `tests/`、`tools/`、`docs/` 文件。此前独立 PCK 和最终 Release 配套 PCK 均无头运行 600 帧通过，最终日志见 `build/validation/exported_pack_600.log` 与 `build/validation/release_headless_final.log`。 |
| Windows Release 导出 | 已安装官方 Godot 4.7.2 Windows x86_64 Release/Debug 模板。`Windows Desktop` 导出 EXE 为 109,168,640 bytes，相邻外置 PCK 为 21,811,000 bytes。EXE 采用现有 `icon.svg`，产品名/描述为 `Drifting is all`，Windows 文件/产品版本为 `0.1.0.0`，项目版本为 `0.1.0`。导出日志为 `build/validation/release_export_versioned.log`。 |
| 真实 Release 无头 600 帧 | 最终带版本元数据的 EXE 与 PCK 退出码 0，日志为 `build/validation/release_headless_final.log`。 |
| 真实 Release 窗口 600 帧 | 最终 EXE 使用 NVIDIA GeForce RTX 3060 Laptop、D3D12 12_0、Forward+，退出码 0。复测将 APPDATA 指向 `build/validation/` 隔离用户目录，日志仅有系统根证书提示，见 `build/validation/release_windowed_final.log`。 |

## 性能基线

测试机 GPU 为 NVIDIA GeForce RTX 3060 Laptop。命令为 `--headless --fixed-fps 120 --script res://tests/bench_multi_car.gd`，在原试车场上让 N 辆车全油门持续漂移画圈，另有 4 辆静止靶车。无头模式只统计 CPU 与物理开销，不含渲染。

| 漂移车辆 | 平均 FPS | 帧耗时 平均 / P95 / P99 (ms) | 物理步 平均 / P95 / P99 / 最大值 (ms) | 漂移占比 |
| --- | --- | --- | --- | --- |
| 1 | 811.8 | 1.232 / 1.486 / 1.731 | 0.574 / 0.652 / 0.761 / 4.977 | 100% |
| 8 | 351.5 | 2.845 / 4.606 / 5.151 | 1.153 / 1.329 / 1.615 / 1.947 | 100% |

数据来自 2026-12-12 本轮基准。120 Hz 物理的单步预算约 8.3 ms，8 车自由漂移的 P99 物理步耗时约为预算的 19%。当前车距设置为 90 × 80 m，避开互撞。碰撞负载由独立 `test_collision_dent_budget.gd` 覆盖。窗口模式下的渲染帧率还没有基线。

## 已知限制与后续事项

1. 真实 Release 启动已验证。干净机器上的 D3D12 依赖与图形兼容性、完整驾驶/手柄交互和双语排版人工走查仍待执行。
2. 项目没有真实音频素材，默认静音。车辆/撞击 SFX、标题音乐和菜单点击音效槽位已经接入。素材路径见 [assets/audio/README.md](../assets/audio/README.md)。
3. 车辆配置中有 9 个字段尚未接入物理，已归入 `Reserved / Future` 分组，详见 [02 车辆规格](02_DRIFT_FEEL_AND_VEHICLE_SPEC.md)。
4. 输入层已支持按车辆分配 provider，但多手柄的设备分配、分屏相机和联机同步尚未实现。追尾与无人机视角均读取当前活动手柄设备。
5. 中英文翻译表、界面接线与设置页语言切换已完成，当前默认简体中文。语言写入设置并在启动恢复。最新界面在两种语言下的完整窗口排版走查尚未执行。
6. `GameMenuSystem`（1283 行）和 `GiantCannonVfx`（1048 行）仍偏大，后续给菜单加新页面或给巨炮加新特效时，适合继续分离视图与效果对象。
7. `tools/bake_scenes.gd` 对已有目标默认拒绝覆盖。需要重新生成时，先同步/备份编辑器手调内容，再显式添加 `--overwrite`，详见 [04 工程约定](04_GODOT_DEV_STANDARDS.md)。
8. 还需在窗口模式走查贴墙漂移、键位冲突互换、方向键拒绝提示、非首个手柄瞄准和无人机移动，以及中英文排版。

## 默认输入

| 功能 | 键盘 / 鼠标 | 手柄 |
| --- | --- | --- |
| 油门、刹车、转向 | `W/S`、`A/D`，另有方向键 | RT、LT、左摇杆 |
| 起漂、氮气 | `Space`、`Shift` | A、X |
| 瞄准、开炮、装卸炮 | 按住右键瞄准，巨炮装备时 `E` 或未被其他动作占用的左键开炮，`Q` 装卸 | LB、RB、Y |
| 复位、无人机视角、暂停 | `R`、`V`、`Esc` | Back、按下右摇杆、Start |
| 调参、遥测（仅开发版） | `Tab`、`F3` | 十字键下、十字键上 |

## 五分钟窗口人工验收

本清单用于检查本轮自动测试覆盖之外的实际画面和交互。当前尚未完成全项人工验收。

| 时间 | 操作 | 通过标准 |
| --- | --- | --- |
| 0:00–0:45 | 在 Godot 3D 编辑器依次打开 `drift_car.tscn`、`giant_cannon.tscn` 和两张地图。选择出生标记、障碍物与挂点。 | 可见真实网格、灯光、碰撞和 Marker3D，能用变换工具选择及拖动。退出本次检查前撤销试验性移动。 |
| 0:45–1:30 | 从主场景启动，标题页选择原试车场，再从暂停菜单切到雪地漂移场并切回。 | 选图卡片、Loading、地图/HUD 对应正确，旧地图退出，画面与输入恢复。 |
| 1:30–2:15 | 正常车辆视角加速、漂移、刹车与复位，装备巨炮并开炮。按 `V` 进入无人机，用鼠标、WASD、升降键和滚轮巡查，再返回车辆。 | 追尾画面稳定，漂移/碰撞/爆炸表现正确，无人机可自由移动，返回后可立即驾驶。 |
| 2:15–3:00 | 分别用键鼠和手柄导航菜单，修改一个驾驶键与一个手柄键，制造同设备按键冲突，并试选固定方向键。 | 新键生效，冲突按约定互换，固定方向键被拒绝。手柄可驾驶、瞄准和控制无人机，键位提示跟随活动设备。 |
| 3:00–4:00 | 拖动三项音量，切换画质、分辨率、帧率上限和语言，返回再进入设置。 | 显示与画质实时生效，语言刷新菜单/HUD/加载提示，选项保存。放入已授权音频后可听出总线音量变化，缺素材时对应槽位静音。 |
| 4:00–5:00 | 将 `build/windows/DriftingIsAll.exe` 与同目录 `DriftingIsAll.pck` 一起启动，检查标题、选图和设置，按 `Tab`、`F3`、`K`。查看 EXE 文件属性版本。 | Release 正常显示，两个开发叠层不出现，测试掉件键无效，设置可恢复，文件/产品版本为 `0.1.0.0`。 |

干净机器 D3D12 依赖与显卡兼容性需在另一台目标 Windows 设备验证。

## 协作约定

- 改漂移或车辆物理后运行控制器、碰撞预算、对局流程测试和三项 600 帧烟测，并说明哪些行为没有自动测试覆盖。
- 加地图、车辆或大量动态物体后运行性能基准，与上表对照。
- 新地图按 04 号文档的地图契约和分组制作，并登记到地图注册表。
- 新玩法写成 `GameModeBase` 子类。新的输入来源写成 `VehicleInputProvider` 子类。
- 改相机或 UI 前阅读 [05 相机、菜单、调参与遥测](05_UX_CAMERA_TWEAK_AND_TELEMETRY_SPEC.md)。
- 新玩法构想放入 [01 设计总纲](01_DESIGN_BIBLE.md) 或 [03 创意库](03_ITEMS_AND_PARTY_IDEAS_POOL.md)，清楚标记尚未实现。
- 不因文档中的默认值覆盖玩家本机 `user://` 配置。
