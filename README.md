<p align="center">
  <img width="112" alt="白底黑鼻的糯米" src="docs/icon.png">
</p>
<h1 align="center">团团光标 · Tuantuan Cursor</h1>
<p align="center">给我家的荷兰猪做了个鼠标。它叫糯米，最喜欢跟着光标跑，停下来就打盹。</p>
<p align="center">A tiny guinea pig that follows your pointer on macOS.</p>
<p align="center">
  <a href="https://github.com/tudoumaomao123-byte/tuantuan-cursor/releases/latest">下载 Mac 版</a>
  &nbsp;·&nbsp; Apple 芯片 &nbsp;·&nbsp; macOS 14 及以上
</p>

## 和糯米玩

<img align="right" src="docs/menubar.png" alt="团团光标菜单栏面板，显示动作、毛色和骨架预览" width="270">

移动鼠标，糯米会从小碎步切换到快跑。换个方向，它会先转身，再跟上。小猪所在的透明窗口会让点击穿过，桌面上的文件和按钮照常使用。

| 你的动作 | 糯米的反应 |
| --- | --- |
| 单击 | 捧起一根胡萝卜 |
| 双击 | 原地蹦一下 |
| 滚动 | 跟着滚动方向转圈 |
| 停留 12 秒 | 趴下来打个盹 |

从菜单栏点小猪头像，可以切换 **27 种花色**。左右拖动预览里的糯米就能看它的侧脸。点「查看骨架」可以看到四条小短腿怎么迈步。

右上角的设置里能调大小、开关绒毛和描边。想继续用系统箭头，关闭「圆点光标」即可。暂停和退出也在这里。

<br clear="all">

## 糯米的下班清单

<p align="center">
  <a href="https://github.com/tudoumaomao123-byte/tuantuan-cursor/releases/download/v1.8/Nuomi-Notion-60fps.mp4">
    <img alt="糯米在清单里跑来跑去，给自己的年终奖添了两个零" src="docs/demo.gif" width="324">
  </a>
</p>

[下载 30 秒完整版 · 3∶4 · 60 fps](https://github.com/tudoumaomao123-byte/tuantuan-cursor/releases/download/v1.8/Nuomi-Notion-60fps.mp4)

短片里的 Notion 清单和操作由动画模拟。桌面应用会跟随鼠标并响应你的操作，不会自行编辑笔记或勾选任务。

## 安装

1. 在 [Releases](https://github.com/tudoumaomao123-byte/tuantuan-cursor/releases) 下载文件名以 `macOS-arm64.zip` 结尾的安装包。
2. 解压后将「团团光标.app」拖入「应用程序」，双击启动。应用常驻菜单栏，主界面从小猪头像打开。
3. 下载包使用本地临时签名，未经 Apple 公证，macOS 可能阻止首次打开。也可以按下方步骤从源码本地构建。

### 在 Codex 输入框上休息

设置中开启「吸附到 Codex 输入框」。若位置有偏差，点「校准上沿」，在 18 秒内点一下输入框上边线的中点。换了布局可以重新校准或点「恢复自动」。

基础跟随无需开启辅助功能。可选的辅助功能定位会查询 Codex 窗口、控件角色与几何位置，不读取输入内容。程序在本机处理指针位置、左键和滚轮事件，偏好保存在本地。

## 从源码运行

需要带 Swift 编译器和 macOS SDK 的 Xcode 或命令行工具。项目使用 AppKit、SwiftUI 和 Core Graphics，构建脚本也会在本地生成应用图标。

```sh
git clone https://github.com/tudoumaomao123-byte/tuantuan-cursor.git
cd tuantuan-cursor
bash build.sh
open "build/团团光标.app"
```

在已登录图形桌面的 Mac 上执行 `bash test.sh`，检查跟随、急转、落脚、吸附和窗口定位。也可执行 `"build/团团光标.app/Contents/MacOS/Tuantuan" --smoke`，短暂显示菜单并验证透明窗口和点击穿透，完成后自动退出。

- [Motion.swift](Native/Motion.swift) 和 [Perch.swift](Native/Perch.swift) 控制跟随、步态、起跳与落地。
- [Rig.swift](Native/Rig.swift)、[Coat.swift](Native/Coat.swift) 和 [Renderer.swift](Native/Renderer.swift) 逐帧计算姿态、毛色和光影。
- [Pointer.swift](Native/Pointer.swift) 中的圆点模式依赖非公开的系统接口，系统更新后可能需要关闭该模式。

## 致谢

感谢 [SpaceX-Vision/CatCursor](https://github.com/SpaceX-Vision/CatCursor) 和 [wxwxOk/cat-cursor](https://github.com/wxwxOk/cat-cursor)。相关版权信息与 MIT 许可文本见 [ThirdPartyNotices.txt](ThirdPartyNotices.txt)，安装包内也附有副本。
