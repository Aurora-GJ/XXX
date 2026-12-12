# data/localization

本目录的 `ui.csv` 已作为 Godot CSV 翻译表载入，包含 `zh_CN` 与 `en` 两列，生成的 `ui.zh_CN.translation` 和 `ui.en.translation` 已登记在 `project.godot`。标题、地图选择、暂停、设置、结果、HUD、重绑提示、加载状态与地图标题/副标题/介绍/规格均通过翻译键读取。设置页提供语言切换，选择会写入 `user://user_settings.json` 并在运行时刷新常驻界面。

项目首次启动时默认使用 `zh_CN`。`InputHub` 从设置存档读取支持列表中的 locale，缺失或非法值回退到 `zh_CN`。界面文本键使用大写蛇形命名，并按 `MENU_`、`SETTINGS_`、`HUD_`、`MAP_`、`INPUT_`、`REBIND_`、`ITEM_` 等前缀分组。

新增翻译时编辑 `ui.csv` 并加入同一行的所有语言。Godot 导入 CSV 后会生成对应 `.translation` 资源，不要手动编辑生成文件。添加其他翻译表时，在 `project.godot` 登记导入资源，并用 `tests/test_localization.gd` 检查关键文本键和地图字段在每种 locale 下都可解析。

翻译表编码为 UTF-8 无 BOM。`zh_CN` 列作为当前默认文本和内容基准。
