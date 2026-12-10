# 《Drifting is all》漂移手感基线与车辆控制参数规格书

> **红线声明**：本文档完整保留旧项目 **2026-12-03 用户认可的驾驶手感基线**（来源：`D:\study_project\Games\DriftingIsAll\docs\optimization\11_驾驶手感基线_2026-12-03.md`、`baselines/feel-2026-12-03/src/core/DriftConfig.ts` 与 `GAME_STATE_AUDIT_AND_OPTIMIZATION_PLAN.md`）。  
> 在 Godot 4 + Jolt 3D Physics 中重构车辆控制器时，**所有基础参数、三档预设、输入语义与物理约束均以此文档为唯一准绳**。

---

## 1. 操控映射与输入语义（锁定）

| 操作 | 默认键位 | 锁定行为语义 |
| :--- | :---: | :--- |
| **油门 / 前进** | `W` | 向前加速；倒车中按 `W` 先强力制动至 0，再无缝切回前进 |
| **刹车 / 倒车** | `S` | 前进中按 `S` 减速至 0 后**无缝切入倒车加速**（支持高速倒车漂移） |
| **左转 / 右转** | `A` / `D` | 抓地态正常转向；漂移态用于持续塑形侧滑角、微调弯线与左右反打；输入经过 `0.015s` 升降滤波 |
| **起漂 / 取消回正** | `Space` | **默认 `hold_to_drift = false`（点按切换，无需长按）**：<br>1. 抓地态点按 `Space` 打开持续起漂等待（`drift_arm_timeout_sec = 0`，不自动超时），按下 `A/D` 且速度达标即起漂；<br>2. 漂移中再次点按 `Space` 停止加大侧滑角、立即触发出弯氮气结算（若已达 Tier 1+）并平滑回正；<br>3. 满槽退漂喷射后，下一物理步允许再次点按 `Space` 立刻续漂；<br>4. 严格忽略长按重复事件（`not event.echo`）。 |
| **手动大喷（可选）** | `Shift` | 当 `FLUX >= 35`（`manual_boost_cost`）时手动释放推进，**不作为漂移或续漂的必需键** |
| **过漂脉冲** | `F` | 满能量（100）时释放 22m 范围环境冲击波（冷却 6s，引爆周边炸药桶/推动物件） |
| **道具切换 / 释放** | `Q` / `E` 或 `左键` | 切换道具槽位 / 释放当前道具 |
| **瞄准视角** | `右键`（或切换键） | 进入 360° 自由视野瞄准模式，45m 射程钳制（详见第 5 节） |
| **快速复位** | `R` | 复位至最近赛道中心线或出生点，速度归零，漂移态关闭 |
| **调参面板 / 视角** | `Tab` / `C` | 打开实时手感调参面板（Tweak Panel）/ 切换追尾视角 |

---

## 2. 锁定车辆控制参数全表（Flow 基准，共 78 项）

> 对应旧版 `DEFAULT_CONFIG`（`PRESETS.flow.overrides` 为空），在 Godot 4 中应封装为 `VehicleDriftConfig`（继承 `Resource`，存为 `.tres` 预设文件，支持编辑器与运行时实时调参）。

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

### 2.4 倒车、180° 翻转与输入模式（5 项）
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

*(注：另有 11 项车库改装乘区字段默认中性值 `0` 或 `1.0`，不改变原厂基线手感。)*

---

## 3. 三档车辆操控预设覆盖表（锁定）

| 参数名 | **Flow（巡航流光）** | **Razor（弯道刀锋）** | **Overdrive（烈日狂暴）** |
| :--- | :---: | :---: | :---: |
| `max_forward_speed` | `74` | `72` | `80` |
| `engine_power_kw` | `460` | `445` | `520` |
| `launch_force_n` | `13800` | `13800` | `15200` |
| `drift_entry_angle_deg` | `7.5` | `10.0` | `9.0` |
| `drift_angle_rate_base` | `28` | `32` | `32` |
| `drift_angle_rate_max` | `30` | `34` | `34` |
| `drift_angle_hold_sec` | `0.24` | `0.18` | `0.20` |
| `drift_angle_relax_rate` | `24` | `26` | `26` |
| `drift_counter_tap_rate` | `42` | `48` | `44` |
| `drift_counter_hold_sec` | `0.26` | `0.18` | `0.24` |
| `drift_counter_rate` | `155` | `175` | `160` |
| `whip_snap_hold_sec` | `0.14` | `0.12` | `0.14` |
| `whip_snap_impulse` | `3.0` | `3.8` | `3.0` |
| `slip_response_rate` | `9.0` | `9.5` | `9.0` |
| `counter_steer_response_rate` | `14.0` | `17.0` | `14.0` |
| `max_slip_angle_deg` | `52` | `55` | `58` |
| `drift_max_slip_high_speed_deg` | `45` | `47` | `46` |
| `drift_radius_min` | `26.0` | `20.2` | `26.0` |
| `tire_mu_grip` | `1.15` | `1.22` | `1.10` |
| `tire_mu_drift` | `1.95` | `2.10` | `1.80` |
| `tier2_boost_mult` | `1.24` | `1.24` | `1.28` |
| `tier3_boost_mult` | `1.32` | `1.32` | `1.36` |

---

## 4. 控制器核心硬约束与算法要点

1. **路径转向与车身侧滑解耦**：
   - 玩家输入与侧滑角 $\beta$ 通过曲率映射 $R(\beta) \in [26\text{m}, 600\text{m}]$ 直接产生**路径偏航需求（Path Yaw Demand）**，再单独控制车身偏航追随 `velocity_angle + slip_angle`。
   - 禁止“车身原地横甩但速度向量继续直冲出弯”。
2. **硬物理限幅常量**：
   - `DriftAngleController` 路径限制：横向加速度 `180 m/s²`、路径 yaw 速度 `2.4 rad/s`、yaw 加速度 `8 rad/s²`、yaw jerk `180 rad/s³`。
   - `DriftPhysics` 漂移限制：轮胎侧向加速度 `28 m/s²`、街机补足侧向加速度上限 `180 m/s²`（至少 2 轮接地时补足轮胎缺口）、车身 yaw 速度 `3.2 rad/s`、车身 yaw 加速度 `18 rad/s²`。
   - 抓地高速横向预算：随速度从 `20.5 m/s²` 平滑降至 `16.2 m/s²`。
   - 硬速度与角速度上限：正向 `98 m/s`（约 `353 km/h`）、倒车 `44 m/s`、总角速度 `12 rad/s`。
3. **视觉弹簧表现（纯表现层，不影响物理）**：
   - 前轮自动反打：`visual_steer = lerp(visual_steer, clamp(-slip_rad * 0.75 - steer * 0.35, -0.58, 0.58), 12 * dt)`。
   - 车身侧倾：`target_roll = clamp(slip_rad * 0.14, -0.14, 0.14)`；加速微抬头、刹车微点头。

---

## 5. 相机与 360° 自由瞄准规范（已拍板锁定）

1. **常规追尾镜头（`DriftCamera`）**：
   - 锚点位于车体中心上方 `1.2m`。
   - **跟随 `velocity_angle` 而非 `heading_angle`**，让大角度侧滑的车身优雅横展在画面中央。
   - 动态 FOV 随速度与氮气在 `64° ~ 82°` 平滑插值；漂移时向甩尾侧横移 `0.95m`。
   - **倒车防眩晕**：严禁瞬间 180° 翻转镜头；倒车时拉远 `+2.2m`、抬高 `+1.4m`，连续倒车超 `1.5s` 再平滑前移注视点。
2. **瞄准模式（360° 无死角视野 + 45m 攻击射程钳制）**：
   - **取消 `±75°` 镜头旋转限制**：鼠标控制纯世界空间轨道角 `yaw`，围绕车辆 **360° 自由旋转**；车辆转向时相机绝不自动回正或甩到车尾；俯仰角保留 `15° ~ 55°` 防穿地限制。
   - **不新增**“非瞄准自动回正”开关；退出瞄准用 `0.35s` 平滑过渡回追尾视角。
   - **攻击距离受限**：解除 `±75°` 射击夹角限制（360° 指哪打哪），**保留 `45m` 最大攻击射程钳制**——准星超过 45m 时，落点钳制在以车辆为中心、半径 45m 的地面圆周上并显示射程边界视觉提示。

---

## 6. Godot 4 + Jolt 3D Physics 移植注意事项

1. **物理步进频率**：在 `project.godot` 中将 `physics/common/physics_ticks_per_second` 设为 **`120`**（与旧版 120Hz 步进完全对齐，确保手感公式和 `dt = 1/120` 数值零漂移）。
2. **坐标轴符号对齐**：Godot 3D 与 Three.js 同为**右手坐标系**（`+Y` 向上，`+X` 向右，`-Z` 为标准节点正前方 `transform.basis.z` 的反方向）。移植角度公式时，只需统一车辆前向为 `-basis.z` 或在 `DriftController` 内明确约定前向矢量，全工程保持一致即可。
3. **刚体与四轮悬挂**：使用 `RigidBody3D`（Jolt 底层开启 CCD `continuous_cd = true`）+ 4 根 `RayCast3D` 自研射线悬挂与街机侧向力补足（**不要直接用 Godot 自带的 `VehicleBody3D`**，因为 `VehicleBody3D` 是拟真胎压模型，无法还原我们的反拟真爽漂与高速曲率映射）。
