# 《Drifting is all》项目文档总索引（Godot 4）

> **当前引擎**：Godot `4.7.2.stable`（标准版 / Typed GDScript / Forward+ / Jolt 3D Physics）  
> **工程根目录**：`D:\GameDevelopment\Game1\DriftingIsAll\`  
> **外部原始素材区**：`D:\GameDevelopment\Game1\`（与工程根目录同级，不直接打包进游戏）  
> **旧版 Three.js 原型参考**：`D:\study_project\Games\DriftingIsAll\`（已封存，仅作设计、数值与手感参考）

---

## 核心常青文档（Living Docs）

| 编号 | 文档路径 | 职责与内容 |
| :---: | :--- | :--- |
| **00** | [00_INDEX.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/00_INDEX.md) | 文档总入口、目录结构与阅读顺序（本文档） |
| **01** | [01_DESIGN_BIBLE.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/01_DESIGN_BIBLE.md) | 游戏设计总纲：产品定位、反拟真爽漂信条、多元美术主题、玩法模式、赛道与 Boss 概览 |
| **02** | [02_DRIFT_FEEL_AND_VEHICLE_SPEC.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/02_DRIFT_FEEL_AND_VEHICLE_SPEC.md) | **锁定手感与车辆控制规格书**：完整保留 2026-12-03 基线 78 项参数、3 套预设、操控算法、相机与 360° 瞄准规则 |
| **03** | [03_ITEMS_AND_PARTY_IDEAS_POOL.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/03_ITEMS_AND_PARTY_IDEAS_POOL.md) | 道具、世界互动与派对创意库：物理整活道具、11 件技能道具、世界互动机制、派对模式、剧情与工坊构想 |
| **04** | [04_GODOT_DEV_STANDARDS.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/04_GODOT_DEV_STANDARDS.md) | **Godot 4 开发与命名规范**：语言选型（Typed GDScript）、工程目录结构、资源/脚本/文档命名规范、架构红线、性能门禁与版权台账 |
| **05** | [05_UX_CAMERA_TWEAK_AND_TELEMETRY_SPEC.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/05_UX_CAMERA_TWEAK_AND_TELEMETRY_SPEC.md) | **视角、调参面板、交互与遥测规格书**：以车为锚/弹簧臂/360°瞄准相机、Tab 白话分层调参+个人默认持久化、右侧实时预览抽屉、刹车断氮防误触与 `F3` 遥测体系 |
| **06** | [06_AI_ONBOARDING_AND_MIGRATION_BRIEF.md](file:///D:/GameDevelopment/Game1/DriftingIsAll/docs/06_AI_ONBOARDING_AND_MIGRATION_BRIEF.md) | **AI 协作者全景交接文档**：引擎更换动因（Three.js → Godot 4）、迁移全过程、当前代码进度与技术债、核心开发理念与 AI 开发指南 |

---

## 扩展文档目录约定

- `docs/specs/`：单个里程碑或大系统的设计/施工规格书，统一命名为 `SPEC_<NN>_<snake_case_topic>.md`（例：`SPEC_01_vertical_slice_drift.md`）。
- `docs/archive/`：阶段验收报告、性能测试记录、复盘日志，统一命名为 `YYYY-MM-DD_<snake_case_topic>.md`。
- **维护铁律**：主目录 `docs/` 下只放带两位编号的核心常青文档（`00_`~`09_`），禁止在 `docs/` 根目录堆放零散的 `V1/V2/V3` 或带日期的临时笔记。
