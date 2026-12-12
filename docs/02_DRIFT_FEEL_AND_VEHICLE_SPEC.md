# 《Drifting is all》漂移手感基线与车辆控制参数规格书

> **当前基线**：车辆手感采用单一统一配置。本文参数表与源码中的 78 个 `VehicleDriftConfig` 字段逐项核对。9 个字段仍是预留或暂未接入运行逻辑，详见本页“运行状态说明”。不提供 Flow、Razor、Overdrive 三套车辆预设。

---

## 1. 操控映射与输入语义

| 操作 | 键盘 / 鼠标 | 手柄默认键位 | 当前行为 |
| :--- | :---: | :---: | :--- |
| **油门 / 前进** | `W` | 手柄右扳机 | 向前加速，倒车时先制动再前进。 |
| **刹车 / 倒车** | `S` | 手柄左扳机 | 前进时制动，速度过零后倒车。踩刹车会中断当前氮气。 |
| **左转 / 右转** | `A` / `D` | 左摇杆 | 抓地转向；漂移时塑造侧滑角并反打。 |
| **起漂 / 收漂** | `Space` | 手柄 A | 默认点按切换。抓地时进入等待起漂状态，满足速度、转向和接地条件后起漂；漂移时点按进入回正并按条件结算氮气。 |
| **手动氮气** | `Shift` | 手柄 X | FLUX 达到消耗门槛后触发推进。 |
| **瞄准 / 开炮** | 按住右键瞄准；巨炮装备时按 `E` 或左键开炮 | 左肩键 / 右肩键 | 当前武器为巨型攻城炮。瞄准时右摇杆调视角。 |
| **装备道具** | `Q` | 手柄 Y | 装上或卸下巨型攻城炮。 |
| **车辆复位** | `R` | 手柄 Back | 返回车辆出生点并清零速度。 |
| **调参 / 遥测 / 暂停** | `Tab` / `F3` / `Esc` | 十字键下 / 十字键上 / Start | 打开调参面板、遥测叠层或暂停菜单。 |
| **测试掉件** | `K` | — | 仅调试构建响应的开发测试快捷键，未纳入可重设的默认动作表。 |

键盘的 `W/S/A/D` 另有方向键辅助绑定。游戏启动时 `InputManager` 会构建运行时动作表并从 `user://user_settings.json` 读取用户改键。

---

## 2. 车辆配置默认值（共 78 项）

> 下表是 `VehicleDriftConfig` 的锁定默认值。运行时车辆通过 `VehicleDriftConfig.create_default()` 读取 `data/vehicles/default_drift_config.tres`，每辆车获得独立副本。该资源当前继承脚本导出的默认值。它不是三套预设之一。个人默认值可通过开发版调参面板保存到用户数据目录。

### 2.1 速度与加减速（8 项）
| 参数名（GDScript `snake_case`） | 基线值 | 单位 / 说明 |
| :--- | :---: | :--- |
| `max_forward_speed` | `74.0` | `m/s`（约 `266.4 km/h`，常规前进极速） |
| `max_reverse_speed` | `36.0` | `m/s`（约 `129.6 km/h`，硬上限 `44 m/s`） |
| `forward_accel` | `32.0` | `m/s²`（强推背起步） |
| `brake_decel` | `14.5` | `m/s²` |
| `coast_drag` | `1.8` | 滑行阻力系数 |
| `drift_accel_factor` | `0.92` | 漂移中油门加速保留倍率 |
| `drift_drag_factor` | `0.45` | 漂移中阻力衰减系数（低损耗高保速） |
| `overdrift_speed_bonus` | `1.18` | Tier 3 超载超漂极速倍率 |

### 2.2 起漂窗口与基础姿态响应（11 项）
| 参数名 | 基线值 | 单位 / 说明 |
| :--- | :---: | :--- |
| `min_drift_speed` | `7.5` | `m/s`（约 `27 km/h` 起漂门槛） |
| `min_reverse_drift_speed` | `6.0` | `m/s`（约 `21.6 km/h` 倒车起漂门槛） |
| `max_slip_angle_deg` | `52.0` | `°`（常规最大侧滑角） |
| `drift_max_yaw_rate` | `3.1` | `rad/s`（最大漂移偏航角速度） |
| `slip_response_rate` | `9.0` | `1/s`（车头平滑追随目标侧滑角速率） |
| `counter_steer_response_rate` | `14.0` | `1/s`（反打时车身姿态追随速率） |
| `drift_angle_return_rate` | `38.0` | `°/s`（取消漂移/回正速率） |
| `drift_end_hold_sec` | `0.06` | `s`（姿态归中稳定后确认结束漂移时长） |
| `drift_arm_timeout_sec` | `0.0` | `s`（`0` 表示持续等待不自动超时） |
| `whip_snap_hold_sec` | `0.14` | `s`（反甩触发保持阈值） |
| `whip_snap_impulse` | `3.0` | `m/s`（反甩切换瞬间小推力） |

### 2.3 渐进侧滑积分器与曲率映射 $R(\beta)$（16 项）
| 参数名 | 基线值 | 单位 / 说明 |
| :--- | :---: | :--- |
| `drift_entry_angle_deg` | `7.5` | `°`（起漂初始建立角，禁止一帧甩大角） |
| `drift_angle_rate_base` | `28.0` | `°/s`（按住方向键的基础建角速度） |
| `drift_angle_rate_accel` | `0.0` | `°/s²`（建角加速度，基线匀速） |
| `drift_angle_rate_max` | `30.0` | `°/s`（建角速度上限） |
| `drift_angle_hold_sec` | `0.24` | `s`（松开方向键后短暂保角时间，便于微调控线） |
| `drift_angle_relax_rate` | `24.0` | `°/s`（超过保角时间后自然松弛扩线速率） |
| `drift_counter_tap_rate` | `42.0` | `°/s`（轻点反打微调外放速率） |
| `drift_counter_hold_sec` | `0.26` | `s`（长按反打超过此阈值进入快速反甩） |
| `drift_counter_rate` | `155.0` | `°/s`（反甩拉过中心角速度） |
| `drift_radius_min` | `26.0` | `m`（满侧滑角对应的最小漂移弯道半径） |
| `drift_radius_max` | `600.0` | `m`（小侧滑角对应的最大漂移弯道半径） |
| `drift_curve_exponent` | `2.05` | 曲率映射非线性指数 |
| `drift_beta_ref_deg` | `45.0` | `°`（曲率映射参考侧滑角） |
| `drift_max_slip_high_speed_deg` | `45.0` | `°`（高速段侧滑角上限） |
| `steer_rise_sec` | `0.015` | `s`（方向键按下滤波时间） |
| `steer_fall_sec` | `0.015` | `s`（方向键松开滤波时间） |

### 2.4 倒车与输入模式（5 项）
| 参数名 | 基线值 | 说明 |
| :--- | :---: | :--- |
| `hold_to_drift` | `false` | 必须默认 `false`（点按切换） |
| `spin_flip_enabled` | `false` | 默认关闭强制 180° 翻转 |
| `spin_flip_min_speed` | `12.0` | `m/s` |
| `spin_rate` | `10.0` | `rad/s` |
| `screen_relative_steer` | `true` | 倒车时按 `A/D` 符合屏幕左右直觉 |

### 2.5 能量槽（FLUX）与三段氮气爆发（15 项）
| 参数名 | 基线值 | 说明 |
| :--- | :---: | :--- |
| `preserve_flux_on_exit` | `true` | 满槽出弯触发 Tier 3 / Overdrift |
| `tier1_sec` | `0.7` | `s`（持续漂移达 Tier 1） |
| `tier2_sec` | `2.0` | `s`（持续漂移达 Tier 2，或触发 Whip-Snap） |
| `flux_charge_rate` | `7.0` | `/s`（基础充能速率） |
| `wall_kiss_flux_mult` | `2.5` | 吻墙充能倍率 |
| `reverse_flux_mult` | `1.4` | 倒车漂移充能倍率 |
| `tier1_boost_mult` | `1.15` | Tier 1 速度倍率 |
| `tier1_boost_sec` | `0.8` | `s`（Tier 1 保底喷射时长） |
| `tier2_boost_mult` | `1.24` | Tier 2 速度倍率 |
| `tier2_boost_sec` | `1.3` | `s`（Tier 2 保底喷射时长） |
| `tier3_boost_mult` | `1.32` | Tier 3 / Overdrift 速度倍率 |
| `overdrift_duration` | `3.0` | `s`（满槽 100 点对应的基准喷射时长） |
| `manual_boost_cost` | `35.0` | 手动 `Shift` 喷射消耗 |
| `manual_boost_mult` | `1.22` | 手动喷射速度倍率 |
| `manual_boost_sec` | `1.2` | `s`（手动喷射时长） |

> **收漂氮气累加规则**：每次 Tier 1+ 收漂都将当前 `flux_energy` 兑换为喷射时长 `max(保底时长, flux / 100 * overdrift_duration)` 并清空能量槽；若旧氮气仍在喷射，新时长**直接累加**到剩余 `boost_timer` 上（不覆盖旧余量），且漂移期间旧氮气正常消耗。

### 2.6 护栏吻墙与宽容碰撞（3 项）
| 参数名 | 基线值 | 说明 |
| :--- | :---: | :--- |
| `wall_kiss_distance` | `1.8` | `m`（车尾距护栏触发吻墙火花距离） |
| `wall_forgiveness_sec` | `0.35` | `s`（轻刮护栏防断连宽容窗口） |
| `wall_scrape_decel` | `11.0` | `m/s²`（擦墙滑行减速强度） |

### 2.7 追尾相机基线（7 项）
| 参数名 | 基线值 | 说明 |
| :--- | :---: | :--- |
| `cam_base_distance` | `7.6` | `m` |
| `cam_base_height` | `3.1` | `m` |
| `cam_base_fov` | `64.0` | `°` |
| `cam_boost_fov` | `82.0` | `°` |
| `cam_drift_lateral_offset` | `0.95` | `m`（漂移时镜头向甩尾侧横移） |
| `cam_reverse_extra_dist` | `2.2` | `m`（倒车拉远） |
| `cam_reverse_extra_height` | `1.4` | `m`（倒车抬高） |

### 2.8 力驱动刚体、轮胎、悬挂与隧道参数（13 项）
| 参数名 | 基线值 | 说明 |
| :--- | :---: | :--- |
| `car_mass_kg` | `1450.0` | `kg`（车身质量） |
| `com_height_m` | `0.32` | `m`（低重心防翻车） |
| `engine_power_kw` | `460.0` | `kW` |
| `launch_force_n` | `13800.0` | `N`（起步牵引力） |
| `aero_drag_coeff` | `0.52` | 空气阻力系数 |
| `aero_downforce_coeff` | `0.0055` | 空气下压力系数 |
| `tire_mu_grip` | `1.15` | 抓地摩擦系数 |
| `tire_mu_drift` | `1.95` | 漂移侧向系数 |
| `tire_corner_stiffness` | `6.5` | 轮胎侧偏刚度 |
| `suspension_damping_ratio` | `0.70` | 悬挂阻尼比 |
| `suspension_rebound_mult` | `1.6` | 悬挂回弹倍率 |
| `tunnel_min_wall_speed_kmh` | `150.0` | `km/h`（隧道上墙最低速度） |
| `tunnel_min_ceiling_speed_kmh` | `190.0` | `km/h`（隧道倒挂天花板最低速度） |

---

## 3. 车辆配置方式

项目只使用一份统一车辆配置，代码默认值作为出厂值。实时调参面板可修改车辆和已挂载道具参数，也可保存到本机 `user://custom_default_config.json`。个人默认文件由用户自行维护，不属于仓库内容。

不实现 Flow、Razor、Overdrive 车辆预设，也不保留预设切换 UI 或预设资源。

---

## 4. 当前控制器与物理实现

1. **路径转向与车身侧滑解耦**：
   - 玩家输入与侧滑角 $\beta$ 通过曲率映射 $R(\beta) \in [26\text{m}, 600\text{m}]$ 直接产生**路径偏航需求（Path Yaw Demand）**，再单独控制车身偏航追随 `velocity_angle + slip_angle`。
   - 禁止“车身原地横甩但速度向量继续直冲出弯”。
2. **当前限幅与运动实现**：
   - 路径偏航目标受 `2.4 rad/s` 限制，路径偏航加速度和 jerk 上限分别为 `8 rad/s²` 与 `180 rad/s³`。漂移路径横向加速度需求上限为 `180 m/s²`。
   - 车辆刚体通过 4 根 `RayCast3D` 施加悬挂力，至少 2 轮接地时施加驱动与侧向控制力。抓地横向预算随速度由 `20.5 m/s²` 下降至 `16.2 m/s²`，漂移状态的侧向控制上限为 `180 m/s²`。
   - 车身目标偏航速率限制为 `±3.2 rad/s`，刚体总角速度硬上限为 `12 rad/s`。正向与倒车速度硬上限分别为 `98 m/s` 和 `44 m/s`。
   - 车辆使用 `RigidBody3D`、开启连续碰撞检测，并以自定义弹簧射线悬挂和街机力控制。没有使用 `VehicleBody3D`。
3. **视觉表现（纯表现层，不影响物理）**：`VehicleVisuals.update()` 根据实际滑移角、输入和加速度更新前轮视觉转角、车身侧倾与俯仰。前轮视觉转角平滑限制在约 ±18.3°，车身侧倾限制在 ±0.10 rad，俯仰限制在 ±0.045 rad。车辆物理与视觉脚本分离，后续修改以 `src/vehicle/vehicle_visuals.gd` 的实现为准。

## 5. 运行状态说明

下列 9 个字段存在于配置表，但当前没有被运行逻辑读取，改动它们不会改变游戏行为：

- **轮胎参数**：`tire_corner_stiffness`。`tire_mu_grip` 与 `tire_mu_drift` 已按各自出厂默认值归一化后接入横向加速度上限与抓地回正力。
- **掉头与隧道**：`spin_flip_enabled`、`spin_flip_min_speed`、`spin_rate`、`tunnel_min_wall_speed_kmh`、`tunnel_min_ceiling_speed_kmh`。对应玩法或场景尚未实现。
- **仍由常量控制的旧参数**：`drift_max_yaw_rate`、`whip_snap_hold_sec`、`com_height_m`。对应运行逻辑使用脚本常量或固定重心值。

墙体接触由仅检测墙体碰撞层的车身侧面/车尾射线判定；漂移期间按 `wall_kiss_distance` 识别贴墙，离墙后按 `wall_forgiveness_sec` 保持短暂宽容窗口。实际墙体接触且法线偏水平时，`wall_scrape_decel` 对沿墙切向速度施加减速。

其余字段用于当前车辆控制、悬挂、氮气、相机或调参持久化。每次改动参数使用方式后，应同步更新本节。

---

## 6. 当前相机与瞄准行为

1. **常规追尾镜头（`DriftCamera`）**：
   - 锚点位于车体中心上方 `1.2m`。
   - 前进时主要跟随 `velocity_angle`，低速时跟随车头方向。倒车时跟随方向按车辆朝向处理，并使用倒车保持时间避免镜头瞬间翻转。
   - 动态 FOV 按速度和氮气调整，基础参数由 `VehicleDriftConfig` 控制；漂移时向侧方平滑横移。
   - 跟随方向以 `2.2 rad/s` 为上限持续平滑追踪目标方向。**倒车防眩晕**：倒车状态持续 `0.45s` 后平滑启用拉远 `+2.2m`、抬高 `+1.4m` 的相机补偿。
2. **瞄准模式**：按住右键进入自由瞄准，鼠标或手柄右摇杆控制视角。俯仰限制为 `-18° ~ 68°`。退出时相机平滑过渡回追尾视角。
3. **射程**：瞄准配置从已装备道具读取。巨型攻城炮代码默认最大射程为 `65m`，超出时将地面落点限制到射程圆边缘并显示射程环。用户调参或个人默认可改变实际射程。

---

## 7. Godot 4 + Jolt 物理约定

1. **物理步进频率**：`project.godot` 当前设为 `120 Hz`，Jolt 为 3D 物理引擎。
2. **坐标约定**：使用 Godot 3D 坐标。车辆前向统一取 `-global_basis.z`。
3. **刚体与四轮悬挂**：使用 `RigidBody3D`、开启连续碰撞检测，并由 4 根 `RayCast3D` 和街机侧向力控制车辆。当前没有使用 `VehicleBody3D`。
