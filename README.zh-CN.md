<p align="center"><img src="Resources/SnipWeave.png" width="92" alt=""></p>
<h1 align="center">SnipWeave</h1>
<p align="center"><strong>长截图多截了一段？往回滚就能裁掉。</strong><br>原生 Mac 截图工具 · 原地标注 · 双击复制 · 本地文字识别</p>

<p align="center"><a href="https://github.com/h8848studio/SnipWeave/releases/tag/v0.9.3"><strong>下载预览版 v0.9.3 与校验文件</strong></a> · <a href="README.md">English</a> · <a href="docs/Guide.zh-CN.md">使用指南</a> · <a href="LICENSE">MIT</a></p>

![手动向下滚动，预览从 420 增至 1380 像素；往回滚动，橙框表示裁剪至 1060 像素](docs/demos/scroll.gif)

**⇧⌘S** 框选滚动区域，慢慢下滚。右侧绿框显示当前拼接位置，往回滚时橙框表示正在裁剪。点「结束并编辑」后即可在整张长图上标注。

| 原地标注 · ⇧⌘A | 放大细节 · M |
| --- | --- |
| ![在选区内画框、加箭头和序号](docs/demos/annotate.gif) | ![拖出两倍放大镜，突出图表中的数字](docs/demos/magnify.gif) |
| 框选后直接画重点，双击空白处复制。 | 放大关键数字，同时保留图表全貌。 |

<sub>动图使用合成数据和应用自身界面离屏渲染，不是用户桌面录像。</sub>

## 快速开始

**v0.9.3：快捷键截图更快。** 按 ⇧⌘A 或 ⇧⌘S 后，多块屏幕并行截图，框选后再加载标注工具栏。连续截图只复用显示器配置，不复用旧画面，也不在后台持续录屏。

**仅支持 Apple 芯片（M1 及后续机型，ARM64）和 macOS 14 及以上版本。** 预览版未经 Apple 公证，系统可能阻止打开。

通过 [Homebrew Tap](https://github.com/h8848studio/homebrew-tap) 安装（如果之前手动安装过，请先退出应用并移走旧版）：

```sh
brew install --cask h8848studio/tap/snipweave
```

已通过 Homebrew 安装？运行 `brew update && brew upgrade --cask snipweave`。

也可安装 Xcode 后在仓库根目录构建：

```sh
bash build.sh
open build/release/SnipWeave.app
```

先退出其他版本，避免快捷键冲突。点击菜单栏带取景框的 **S**，按提示在「系统设置 → 隐私与安全性」允许 SnipWeave 录制屏幕，必要时重新打开应用。手动滚动不需要辅助功能权限。

| 操作 | 默认快捷键 |
| --- | --- |
| 截取区域或窗口可见部分 | ⇧⌘A 后拖动或单击 |
| 微调选区 | 方向键移动 1 像素，按住 Shift 移动 10 像素 |
| 滚动长截图 | ⇧⌘S 后框选 |
| 选择、调整标注 | V |
| 识别文字 / 二维码 | O / Q |
| 取色 / 放大镜标注 | P / M |
| 复制 / 保存 / 取消 | 双击或回车 / ⌘S / Esc |

**多屏截图**：在横屏按 ⇧⌘A 或 ⇧⌘S，可以先把鼠标移到竖屏再框选，反过来也一样。按下鼠标后锁定当前屏幕，其余屏幕恢复正常。选区不能跨越两块屏幕。框选前按 Esc 可退出所有屏幕。

**长截图：** 尽量避开固定栏，只选择滚动内容。等缩略图出现后慢慢下滚，上滚可裁掉多截的部分。点击「结束并编辑」后即可标注整张长图。重复行、空白区域、动画和快速滚动可能造成错拼。高度不再增加时，稍微往回滚再试，分享前请检查成图。上限为 32000 像素高或 4500 万像素。

**已有图片：** 点击菜单栏 →「编辑剪贴板图片…」，标注后可以贴图置顶、添加背景或复制。偏好设置支持调整快捷键、工具栏、背景及语言。默认跟随系统，中文系统显示简体中文，其他系统显示英文。

## 保存文件

「偏好设置 → 导出」可设置截图与贴图的默认保存目录、文件名模板和格式。例如 `SnipWeave-{date}-{time}-{width}x{height}` 会填入本地日期、时间与成图像素尺寸。扩展名自动添加。保存时仍会弹窗确认路径，复制始终使用 PNG。

- **PNG**：默认格式，保留透明度。
- **JPEG**：可调画质，透明区域填白。
- **无损 WebP**：保留透明度，单边最多 16384 像素，超限时可改存 PNG。编码针对纯色界面，照片或渐变可能比 PNG 更大。

## 隐私与限制

- 不在后台检查更新。默认构建未配置发布仓库，点击「检查更新」也不会联网。配置后仅在手动点击时向 GitHub 查询最新正式版本，不发送图片，需手动下载安装。
- 截图、拼接、OCR 和二维码识别均在本地完成，不上传截图，不自动打开识别出的链接。
- 只在主动选择编辑时读取剪贴板图片。复制会替换剪贴板内容。历史默认关闭，打开后仅保存在本次运行的内存中，关闭历史或退出即清空。
- 窗口选取只截取屏幕上可见的矩形，不还原被遮挡内容。马赛克不等于安全脱敏，请移除敏感内容后再分享。

## 构建和测试

```sh
bash Scripts/test.sh --core   # 合成图拼接测试
bash Scripts/test.sh          # 完整测试，需要图形登录会话
bash Scripts/package.sh       # 生成 DMG 和 SHA-256 校验文件到 dist/
```

测试和发布均仅构建 ARM64 版本，不支持 Intel Mac。

默认使用临时签名，不是 Developer ID 签名，未经过 Apple 公证。重新构建后可能需要再次授权。可以通过环境变量 `SNIPWEAVE_SIGN_IDENTITY` 指定已有的本机签名身份。打包脚本不会公证、上传或发布文件。替换已有安装前请先备份。

[参与开发](CONTRIBUTING.md) · [版本记录](CHANGELOG.md) · [MIT 开源协议](LICENSE)

## 社区交流

[LINUX DO](https://linux.do/) · 真诚、友善、团结、专业

---

<p align="center"><img src="docs/brand/H8848-Studio.png" width="228" alt="H8848 Studio"></p>
