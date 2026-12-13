# Barnacle Scraper 🦪

刮藤壶解压小游戏 —— Godot 4 原型。手指（或鼠标）划过藤壶把它刮下来，所有画面和音效都由代码生成，不需要素材文件。

## 第一次运行

1. 去 https://godotengine.org/download 下载 **Godot 4.5**（标准版，不要选 .NET 版）。它是一个免安装的 exe，解压就能用
2. 打开 Godot → **Import** → 选择本文件夹里的 `project.godot`
3. 按 **F5** 运行。鼠标按住拖动就等于手指在刮

## 调手感

`main.gd` 最上面的几个常量就是手感参数：

| 常量 | 作用 |
|---|---|
| `TOOL_RADIUS` | 刮刀的判定范围 |
| `HP_PER_RADIUS` | 藤壶有多难刮 |
| `HITSTOP_BASE` | 刮掉时画面停顿多久（顿帧） |
| `COMBO_WINDOW` | 连击判定的时间窗口 |
| `HAPTIC_MS` | 震动时长 |

刮掉一个藤壶时的所有效果都在 `pop()` 这个函数里：飞出的壳、碎屑、水花、音效、顿帧、画面震动和手机震动。

## 在 iPhone 上试玩

1. Godot 菜单 **Editor → Manage Export Templates → Download and Install**（只需要装一次）
2. **Project → Export**，选 **Web**，点 **Export Project**，导出到 `build/web/`
3. 去 itch.io 注册账号，新建项目，Kind of project 选 **HTML**，把 `build/web` 里的所有文件打成 zip 上传，勾选 “This file will be played in the browser”。项目可以先设成 Draft，只有自己能看
4. 用 iPhone 的 Safari 打开项目链接

震动说明：安卓浏览器用标准的震动接口；iPhone Safari 不支持这个接口，所以改用一个隐藏的开关控件来触发系统触感（代码在 `web/head_include.html`）。这是一个绕路的办法，强度固定，以后 iOS 更新也可能失效。

## 导出 Windows 版（上 Steam 用）

**Project → Export → Windows Desktop → Export Project**，会生成一个 exe 文件。

## 下一步可以做

- [ ] 升级系统：更大的刮刀、自动刮的帮手
- [ ] 换场景：礁石 → 渔船 → 货轮 → 鲸鱼 → 海龟
- [ ] 正式的画面和音效素材
