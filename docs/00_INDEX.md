# Drifting is all 项目文档

> 项目文档入口与阅读顺序。当前实现以仓库源码、`.tscn` 场景和 `project.godot` 为准，本文档记录已核实的项目状态。最后核对日期：2026-12-12。

## 文档索引

| 文档 | 用途 |
| --- | --- |
| [01_DESIGN_BIBLE.md](01_DESIGN_BIBLE.md) | 核心设计总纲（基础思想活文档，随开发持续优化）：剧情“安全期狩猎↔灾害期改装”循环、盲漂地图铁律、派对矩阵与路线图。 |
| [02_DRIFT_FEEL_AND_VEHICLE_SPEC.md](02_DRIFT_FEEL_AND_VEHICLE_SPEC.md) | 漂移参数、输入语义、车辆物理和当前控制实现。手感参数为单一统一配置，不采用三套预设。 |
| [03_ITEMS_AND_PARTY_IDEAS_POOL.md](03_ITEMS_AND_PARTY_IDEAS_POOL.md) | 已实现巨型攻城炮及尚未实现的道具、模式和剧情构想。 |
| [04_GODOT_DEV_STANDARDS.md](04_GODOT_DEV_STANDARDS.md) | 工程结构、场景烘焙流程、代码约定、Debug/Release 规则、验证与导出方式。 |
| [05_UX_CAMERA_TWEAK_AND_TELEMETRY_SPEC.md](05_UX_CAMERA_TWEAK_AND_TELEMETRY_SPEC.md) | 相机、无人机视角、菜单、设置、HUD、调参与遥测行为。 |
| [06_PROJECT_STATUS_AND_HANDOFF.md](06_PROJECT_STATUS_AND_HANDOFF.md) | 当前项目快照、模块职责、验证结果、性能基线和接手须知。 |

目录说明文件：

- [assets/audio/README.md](../assets/audio/README.md) 记录音效文件槽位和音频总线。
- [data/localization/README.md](../data/localization/README.md) 记录多语言接入方式。

## 阅读顺序

1. 新协作者先读 06 号交接文档与本文档。
2. 改车辆、漂移或输入前读 02 号文档。
3. 改相机、菜单、设置或 HUD 前读 05 号文档。
4. 新增道具、地图或玩法前读 01、03、04 号文档。
5. 修改工程结构、场景或引入素材前读 04 号文档。

## 文档维护

- 以现有代码行为描述“当前实现”，以明确的“构想”或“待实现”标注未来内容。
- 用户确认的方向决策优先于旧笔记。当前决定为不做 Flow、Razor、Overdrive 三套车辆预设。
- 玩家本机数据保存在 Godot 的 `user://` 目录，包括 `user_settings.json`（显示、画质、音量、输入）和 `custom_default_config.json`（开发版的个人手感默认）。这些属于运行环境数据，不写入仓库，也不因文档整理而修改。
- 核心文档在 `docs/` 根目录使用 `NN_UPPER_SNAKE_CASE.md`。专项施工说明与验收记录仅在确有内容时放入 `docs/specs/` 或 `docs/archive/`。
- 使用相对 Markdown 链接，避免绑定某台电脑的绝对路径。