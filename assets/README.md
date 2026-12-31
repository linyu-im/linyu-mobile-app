# 移动端资源清单

| 文件 | 来源与用途 |
| --- | --- |
| `icons/` | 林语移动端绘制的 `nav-*.svg`、客户端及原型中复用的图标和 Phosphor Icons。保留 SVG 源注释和 [Phosphor 的 MIT 声明](PHOSPHOR-LICENSE.txt) |
| `sticker/`、`mood/`、`file/` | 林语客户端的林语小鸟、心情和文件类型素材 |
| Android `res/raw/` 与 iOS `Runner/` 中的 `linyu_*.wav` | `linyu_message.wav` 是移动端消息提示音。语音和视频通话使用的 `linyu_call.wav` 与 `linyu_video.wav` 由桌面端 `src/assets/sounds/call.wav` 转码，两个平台使用相同音频 |
| 启动屏、应用图标和 `paper/linyu-mark.png` | 林语「林间声浪」定稿。iOS 使用白底原图，旧版 Android 沿用桌面工程的多密度导出图，透明图形与桌面端 `public/linyu.svg` 同源 |
| `typography/` | 缺省使用设备字体。自行取得 MiSans 后，可参照[使用说明](typography/README.txt)在本机启用 |
| [`.preview/`](../.preview/) | README 使用的 Flutter 界面截图。头像和风景图来自林语演示环境，账号、消息和文件列表使用示例数据。截图只用于项目展示，不随应用打包 |

透明图形的母版和导出脚本位于 [tool/brand](../tool/brand/)。改动母版时运行 `./tool/brand/export.ps1` 同步 Flutter、Android 自适应图标及两端启动屏。启动屏图形宽度为 112 逻辑像素，保持全屏居中。构建应用无需运行导出脚本。

代码许可与素材来源分别维护。提交通用图标时保留原始署名，并确认 Android 和 iOS 包中路径大小写准确。发布前按实际分发的资源核对图片、字体、品牌标识及第三方库授权。不要把本机字体、个人聊天、真实头像、测试账号或从用户设备导入的文件放进资源目录。
