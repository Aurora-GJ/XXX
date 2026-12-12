# 音频素材目录

现有车辆和撞击音效通过命名槽位加载。把同名 `.ogg` 或 `.wav` 文件放进对应子目录即可使用。缺少素材时播放器保持静音，不会生成占位音。

## 槽位

| 路径和文件名 | 用途 | 播放行为 |
| --- | --- | --- |
| `sfx/engine_loop.ogg` | 玩家车辆引擎循环 | 循环 |
| `sfx/tire_screech_loop.ogg` | 玩家车辆轮胎尖叫 | 循环 |
| `sfx/drift_toggle.ogg` | 起漂 / 收漂 | 单次 |
| `sfx/whip_snap.ogg` | 反甩 | 单次 |
| `sfx/boost_fire.ogg` | 氮气 | 单次 |
| `sfx/impact_crash.ogg` | 重撞 | 单次 |
| `sfx/impact_scrape.ogg` | 擦碰 | 单次 |
| `sfx/part_detach.ogg` | 零件脱落 | 单次 |
| `music/title_theme.ogg` | 标题与游戏音乐总线 | 循环，走 `Music` |
| `ui/button_click.ogg` | 界面按钮确认 | 单次，走 `UI` |

所有文件也可用 `.wav` 扩展名。循环设置由代码处理，不需要修改导入选项。车辆和撞击声走 `SFX` 总线。总线音量由设置菜单中的主音量、音效音量和音乐音量控制。

把外部素材放入项目时，在本目录记录作者、来源和许可要求，并随文件保存必要的许可文本。
