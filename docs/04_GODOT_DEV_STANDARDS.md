# Godot 工程约定

> 记录当前项目的技术基线、工程结构和改动约定。具体实现以 `project.godot`、`.tscn` 场景与脚本为准。最后核对日期：2026-12-12。

## 技术基线

- Godot 4.7.2 stable 标准版，强类型 GDScript。
- Forward+ 渲染，Windows 渲染驱动为 D3D12。
- Jolt 3D Physics，物理频率 120 Hz，开启物理插值。
- 物理层依次为 `track`、`wall`、`vehicle`、`dynamic_prop`。
- 主场景为 `res://scenes/main.tscn`，根节点脚本 `GameManager`。
- 自动加载节点为 `InputManager`（类名 `InputHub`，脚本 `src/core/input_manager.gd`）和 `GameAudioManager`（脚本 `src/audio/game_audio_manager.gd`）。
- 音频总线布局为 `res://default_bus_layout.tres`。

## 工程结构

```text
project.godot / default_bus_layout.tres / export_presets.cfg
assets/
  audio/README.md            # 音频槽位说明，素材分放 sfx/、music/、ui/
  fonts/                     # Barlow Condensed（标题字体）
  models/vehicles/           # 自制 car_muscle_gray.glb
  ui/map_previews/           # 选图卡片与加载页预览图
data/
  localization/              # 中英文 ui.csv、导入翻译资源和接入说明
  maps/                      # MapDefinition / MapRegistry 资源与烘焙出的赛道、地形网格和贴图
  vehicles/                  # default_drift_config.tres、车辆模型定义和 muscle_car/ 部件网格
scenes/
  main.tscn                  # 入口：WorldRoot + UIRoot
  tracks/drift_arena.tscn    # 原试车场（PROVING GROUND）
  tracks/frozen_drift_arena.tscn  # 雪地漂移场（FROZEN CRATER）
  vehicles/drift_car.tscn    # 玩家车与靶车共用预制体
  items/giant_cannon.tscn    # 巨型攻城炮预制体
src/
  audio/ camera/ core/ items/ tracks/ ui/ vehicle/
tests/                       # 单元测试与性能基准，不进入导出包
tools/                       # 场景烘焙脚本与各场景构建器，不进入导出包
docs/
```

### 入口与地图

- `scenes/main.tscn` 的节点为 `Main`（`GameManager`，始终处理）、`WorldRoot`（当前地图）和 `UIRoot`。`UIRoot` 下静态放置 `ArcadeHud`、`GameMenuSystem`、`LoadingOverlay`。Debug 运行时 `GameManager` 才创建 `TweakPanel` 与 `TelemetryOverlay`，Release 不实例化开发 UI。UI 跨地图常驻，地图脚本不创建任何 UI，也不调用 `change_scene_to_file()`。
- 地图登记在 `data/maps/map_registry.tres`。每张地图一份 `MapDefinition`（`map_id`、`scene_path`、标题、副标题、描述、要点、预览图、主色）。标题页与暂停菜单的选图卡片都由注册表生成。
- `GameManager.load_map(map_id)` 检查 registry、请求并发状态和目标地图资源，再用 `ResourceLoader.load_threaded_request()` 后台加载，加载期间显示 `LoadingOverlay`。主线程实例化前核对请求归属，地图就绪后验证它继承 `ArenaBase` 且已创建玩家车与追尾相机。失败会清理请求/覆盖层并返回标题。切图时旧地图先移出并释放。
- 地图根节点必须继承 `ArenaBase`，对外提供 `get_player_car()`、`get_chase_camera()`、`get_active_camera()`、`get_track_timer_source()`、`reset_arena()`。`ArenaBase` 在 `Spawns/PlayerSpawn` 处生成玩家车，在 `Spawns/` 下直属且 `spawn_role = &"target_car"` 的 `Marker3D` 处生成靶车。普通标记不会生成车辆。靶车漆色可用 `body_paint_color` / `accent_paint_color` 元数据指定。`DynamicProps/` 下所有刚体会登记初始全局变换用于复位。复位过程跳过已释放或待删除的刚体，并清理失效条目。
- 新增地图时创建 `ArenaBase` 场景，按 `Environment/`、`StaticGeometry/`、`Track/`（可选）、`Spawns/`、`DynamicProps/` 分组，放置 `PlayerSpawn`，并只给靶车标记添加 `spawn_role = &"target_car"`。之后新建 `MapDefinition` 加入注册表。

### 游戏状态与玩法模式

- `GameManager.GameState` 有 `LOADING`、`TITLE`、`COUNTDOWN`、`PLAYING`、`PAUSED`、`RESULTS`。`COUNTDOWN` 锁定玩家车辆输入并显示准备提示，`PLAYING` 恢复输入，`RESULTS` 锁定输入、暂停世界并显示结果面板。结果操作可重新开始或返回标题。
- 玩法规则写在 `GameModeBase` 子类里，通过 `GameManager.set_game_mode()` 切换。可覆盖的钩子为 `uses_countdown()`、`start_countdown()`、`on_arena_loaded()`、`on_play_started()`、`on_arena_reset()`、`on_arena_unloading()`。倒计时结束发 `countdown_finished`，对局结束发 `mode_finished(results)`。
- 非玩法状态下世界暂停，`Hitstop.force_reset()` 会把 `Engine.time_scale` 恢复为 1。
- 地图加载采用单请求锁，正在加载或主线程完成场景设置时发起的第二个切换请求会被忽略。请求完成时会验证资源类型、Arena 基类、玩家车和追尾相机。测试覆盖并发请求不交错、缺少玩家车的坏地图回收状态，以及地图内刚体释放后复位安全。

### 车辆、道具与输入

- `drift_car.tscn` 内含 `ChassisCollider`、`VisualRoot`（车身部件与 `ItemHardpoints` 挂点）、`WheelRays`、`WallKissRays`、`VehicleVfx`。脚本分为 `drift_car.gd`（刚体、悬挂、驱动转向、吻墙、道具与伤害）、`vehicle_visuals.gd`（车轮、车身姿态、尾灯尾焰）、`vehicle_vfx.gd`（胎烟、火花、冒烟、环形缓冲胎痕）和 `chassis_rig.gd`（车壳部件、耐久、凹陷与掉件）。
- 玩家本地输入 provider 只由 `is_player_controlled` 控制，AI/回放等自定义 provider 可属于非本地玩家车辆。`controls_enabled` 统一锁定或释放某辆车的输入，模式倒计时、结算都用该接口。
- GLB 路径和分件分类保存在 `data/vehicles/muscle_car/model_definition.tres`，构建器读取 `VehicleModelDefinition`。资源集中配置处理后网格目录、车轮索引、玻璃/尾灯/装饰分类和损伤 socket。新车型仍需满足当前四轮、socket、碰撞盒和 `VehicleVisuals` 节点结构契约，不能仅换入任意 GLB。
- 碰撞损伤立即更新耐久与掉件，网格凹陷和法线重建进入有界队列，每个渲染处理帧由 `Engine.get_process_frames()` 控制一次共享预算，同时限制顶点处理和网格上传数量。复位取消待处理作业并恢复原始共享网格。`tests/test_collision_dent_budget.gd` 覆盖 8 车碰撞预算和延迟凹陷完成。
- 车辆节点在 `_ready()` 缓存其编辑器场景中的出生变换。`reset_vehicle()` 恢复该变换、刚体速度、车壳耐久/凹陷和掉落碎片，并调用每个挂载道具的 `on_vehicle_reset()`。挂载逻辑拒绝重复实例和冲突 socket，成功挂载调用 `on_mounted()`，卸载调用 `on_unmounted()`。新增道具应实现自己的清理约定。
- 运行时姿态动画需从缓存的编辑器休息姿态计算目标变换，避免程序化赋值覆盖人工调整的场景基准旋转或道具挂点。`tests/test_scene_edit_rest_pose.gd` 回归检查车辆车壳与巨炮挂载休息变换。
- `giant_cannon.tscn` 标出 `TurretPivot` 与 `MuzzlePoint`。射击逻辑在 `giant_cannon.gd`，炮体动画在 `giant_cannon_visuals.gd`，特效在 `giant_cannon_vfx.gd`。特效复用共享网格与材质，炮弹、冲击波、爆炸和弹坑使用固定上限的对象池。
- 每辆车的输入来自一个 `VehicleInputProvider` 子节点。接口为 `player_id: int`、`fill_input(out: VehicleInput)`（每个物理帧调用一次，按键边沿只报告一次）和 `set_input_enabled(enabled: bool)`。本地玩家使用 `LocalPlayerInputProvider`。AI、回放、分屏或联机只需要新写一个 provider。
- 道具只读取所属车辆的 `VehicleInput`（`equip_item`、`fire_item`、`aim_mode` 边沿），不直接监听全局键鼠事件。
- 输入动作以 `InputHub` 为运行时唯一来源。`project.godot` 的 `[input]` 段与之保持一致，供编辑器查看。
- 车辆控制采用 `RigidBody3D`、射线悬挂与力控制，不使用 `VehicleBody3D`。车辆默认手感只有一份，即 `data/vehicles/default_drift_config.tres`。`drift_config.gd` 里尚未接入物理的字段归在 `Reserved / Future` 分组。

### 场景烘焙

`tools/bake_scenes.gd` 调用 `tools/builders/` 下的构建器，把车辆、巨炮和两张地图重新生成为 `.tscn`，同时写出 `data/` 下的网格与贴图资源。当前 builder 仍是这些烘焙资产的生成源，尤其是地图几何、地形形状及运行时出生标记位置。Godot 3D 编辑器可直接查看烘焙出的场景，但直接编辑烘焙结果并不会回写到 builder。

```powershell
& "D:\GameDevelopment\Godot\Godot_v4.7.2-stable_win64_console.exe" `
  --headless --path "D:\GameDevelopment\Game1\DriftingIsAll" `
  --script res://tools/bake_scenes.gd -- drift_arena --overwrite
```

目标名为 `car`、`cannon`、`drift_arena`、`frozen_arena`，不写目标时选择全部。若已有目标 `.tscn`，脚本默认报错并跳过。确认已备份或同步好编辑器改动后，才显式添加 `--overwrite`。对应 `.res` 和 `.tres` 生成资源仍由 builder 写入，运行烘焙前也应检查其输出目录和覆盖范围。烘焙结果可在编辑器里检查，但手动修改不会回写到 builder。

### 开发工具与正式版

`GameManager.is_dev_tools_enabled()` 返回 `OS.is_debug_build()`。编辑器运行和 Debug 导出时为真，Release 导出时为假。Release 下：

- 不创建调参面板（`Tab`）和遥测面板（`F3`），改键页与 HUD 也不显示这两项。
- `K` 测试掉件键无效。
- 车辆只使用出厂 `default_drift_config.tres`，不读取也不写入 `user://custom_default_config.json`。

### 设置存档

- `user://user_settings.json` 带 `schema_version`，当前为 2。`InputHub.apply_saved_settings()` 逐项校验类型和范围，非法值回落默认。缺少版本号的旧文件会迁移并重写。旧版游戏读取未来版本文件时保留未知字段和较高 schema 号，后续保存已识别的字段会合并到原数据，避免降级覆盖。
- 保存内容包括语言、全屏、垂直同步、窗口分辨率、帧率上限、画质预设、三项音量、瞄准设置和键位。
- 显示与画质设置只在非无头模式下应用，启动时自动恢复。

### 音频与本地化

- 总线为 `Master`，以及汇入它的 `SFX`、`Music`、`UI`。车辆与撞击音效走 `SFX`。
- `GameAudio` 加载 `assets/audio/sfx/`、`assets/audio/music/`、`assets/audio/ui/` 下的 OGG/WAV 槽位。`GameAudioManager` 自动接入标题音乐和动态 UI 按钮点击音。缺少素材时静音，无头模式不创建播放器。槽位清单见 [assets/audio/README.md](../assets/audio/README.md)。
- `data/localization/ui.csv` 的中文/英文表已通过 `project.godot` 注册，界面和地图描述从运行时翻译表取值。设置页通过 `InputHub.set_locale()` 切换简体中文和英文，写入设置并发出 `locale_changed` 刷新菜单、HUD 和加载页。接入说明与词条约定见 [data/localization/README.md](../data/localization/README.md)。

## GDScript 约定

- 变量、参数和返回值声明明确类型。
- 函数、变量和信号使用 `snake_case`，类名与节点名使用 `PascalCase`，常量使用 `SCREAMING_SNAKE_CASE`。
- 在 `_process()` 与 `_physics_process()` 中复用缓存的节点引用和缓冲区，避免每帧分配。
- `src/core/` 只承载流程、配置和输入数据，不直接依赖具体 UI、音频或特效节点。
- 新的静态内容优先做成 `.tscn` 或 `.tres`，脚本只负责运行时行为。需要节点查找的逻辑优先用物理查询、分组或导出引用，避免依赖固定的子节点层级。
- 道具继承 `VehicleItemBase`，通过它提供参数、瞄准配置和 HUD 状态。车辆可复用 `DriftCar.apply_item_recoil()` 与 `apply_item_mount_impulse()` 处理物理道具的后坐与挂载冲击。

## 素材

现有车模型由用户自制。项目没有使用外部模型、音频或贴图包。新增外部素材时记录作者、来源和许可要求，并把必要的许可文本随素材保存。

## 命名与文档

- 脚本、场景和资源文件使用小写 `snake_case` 英文名。
- 文档根目录使用 `NN_UPPER_SNAKE_CASE.md`。编辑对应的常青文档，不复制出“最终版”或版本副本。
- 文档内使用相对 Markdown 链接。

## 验证

表中 `$godot` 指 `D:\GameDevelopment\Godot\Godot_v4.7.2-stable_win64_console.exe`，`$proj` 指项目目录 `D:\GameDevelopment\Game1\DriftingIsAll`。

| 用途 | 命令 |
| --- | --- |
| 漂移控制器单元测试 | `& $godot --headless --path $proj --script res://tests/test_drift_controller.gd` |
| 设置存档迁移测试 | `& $godot --headless --path $proj --script res://tests/test_settings_migration.gd` |
| 模式流程、地图切换和资源释放 | `& $godot --headless --path $proj --script res://tests/test_game_mode_flow.gd` |
| 多车碰撞与凹陷预算 | `& $godot --headless --fixed-fps 120 --path $proj --script res://tests/test_collision_dent_budget.gd` |
| 音频槽位和总线 | `& $godot --headless --path $proj --script res://tests/test_audio_slots.gd` |
| AI / 回放输入来源与控制锁定 | `& $godot --headless --path $proj --script res://tests/test_vehicle_input_provider.gd` |
| 爆炸查询、特效池与多所有者顿帧 | `& $godot --headless --path $proj --script res://tests/test_giant_cannon_vfx_lifecycle.gd` |
| 翻译资源、地图文本与语言切换 | `& $godot --headless --path $proj --script res://tests/test_localization.gd` |
| 场景人工休息姿态保持 | `& $godot --headless --path $proj --script res://tests/test_scene_edit_rest_pose.gd` |
| 主场景 600 帧烟测 | `& $godot --headless --path $proj res://scenes/main.tscn --quit-after 600` |
| 原试车场 600 帧烟测 | `& $godot --headless --path $proj res://scenes/tracks/drift_arena.tscn --quit-after 600` |
| 雪地漂移场 600 帧烟测 | `& $godot --headless --path $proj res://scenes/tracks/frozen_drift_arena.tscn --quit-after 600` |
| 多车性能基准 | `& $godot --headless --fixed-fps 120 --path $proj --script res://tests/bench_multi_car.gd -- --cars=1,8` |

- 前九项回归测试输出对应 `ALL ... PASSED` 且退出码为 0 即通过。烟测需三张场景都跑过。
- `test_game_mode_flow.gd` 会故意加载缺少玩家车辆的 `broken_test_map`，预期出现对应的 `GameManager` 加载失败输出。该用例需同时验证坏 Arena 已释放、Loading 已关闭且地图请求锁已清除。正常三张场景烟测应没有脚本错误，坏地图回归应满足自身预期断言。
- 基准脚本最后一行是 `BENCH_RESULT {json}`，包含平均 FPS、帧耗时与物理步耗时的平均值、P95、P99，并在漂移占比低于 90% 时失败。窗口模式用非 console 版 Godot 去掉 `--headless` 运行，会把渲染开销也算进去，测之前先在设置里关掉垂直同步。每次加内容后跑一次，与 06 号文档里的基线对照。
- 无头模式会输出用户日志目录和 Windows 根证书相关的环境报错，与项目无关。
- 无头测试只覆盖逻辑，驾驶手感、画面和手柄仍需窗口模式人工验收。

## 导出

`export_presets.cfg` 提供 `Windows Desktop` 预设（x86_64，输出到 `build/windows/DriftingIsAll.exe`，`build/` 已加入 `.gitignore`）。导出包含全部资源与 `default_bus_layout.tres`，排除 `tests/`、`tools/`、`docs/`。

- 本机已安装官方 Godot 4.7.2 Windows x86_64 Release 与 Debug 导出模板，当前 preset 可直接导出。新开发机可在编辑器“编辑器 → 管理导出模板”中安装同版本模板。
- 只导出资源包时可用 `& $godot --headless --path $proj --export-pack "Windows Desktop" <输出路径>.pck`，不需要模板。
- 正式发布用 `--export-release "Windows Desktop"`，测试版用 `--export-debug`。两者的开发工具区别见上文。
- 产物包含相邻的 `DriftingIsAll.exe` 与 `DriftingIsAll.pck`，分发时保留二者。preset 启用了 EXE 资源修改，使用仓库现有 `icon.svg` 写入图标，产品名和描述均为 `Drifting is all`。当前开发版本基线为 `0.1.0`，Windows 文件/产品版本为 `0.1.0.0`。
- 本轮真实 Release 已在当前机器完成无头 600 帧和 D3D12 / Forward+ 窗口 600 帧启动烟测。具体产物与日志见 [06 项目状态与交接](06_PROJECT_STATUS_AND_HANDOFF.md)。干净机器的图形兼容性与完整驾驶/手柄/排版人工验收仍待执行。
