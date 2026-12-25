import Foundation

enum UILanguage {
  static let key = "interfaceLanguage"
  static let defaultChoice = "system"
  static func usesEnglish(_ choice: String?, preferred: String?) -> Bool {
    switch choice ?? defaultChoice {
    case "en": return true
    case "zh-Hans": return false
    default:
      return Locale.Language(identifier: preferred ?? "en").languageCode?.identifier != "zh"
    }
  }
  static var english: Bool {
    usesEnglish(UserDefaults.standard.string(forKey: key), preferred: Locale.preferredLanguages.first)
  }
  // Chinese tool IDs and stored preferences stay unchanged across languages.
  static let translations = [
    "编辑剪贴板图片…":"Edit Clipboard Image…",
    "请先复制图片（最多 4500 万像素，单边不超过 32000 像素）。":"Copy an image first (up to 45 MP, maximum 32,000 px per side).",
    "单击选窗口 · 拖动框选 · 方向键微调 · 双击复制":"Click a window · Drag to select · Arrows to adjust · Double-click to copy",
    "单击选窗口 · 方向键移动 1 像素 · Shift 加速至 10 像素":"Click a window · Arrows move 1 px · Shift + arrows move 10 px",
    "导出":"Export","上次保存的位置":"Last used folder","选择目录…":"Choose Folder…",
    "文件名模板":"Name template","文件格式":"File format","画质":"Quality",
    "JPEG 会将透明区域转为白色。":"JPEG replaces transparency with white.",
    "无损 WebP 单边最多 16384 像素，超限时可改存 PNG。":"Lossless WebP: up to 16,384 px per side. Use PNG for larger images.",
    "保存前可确认文件名和位置。复制始终使用 PNG。":"Confirm the name and location before saving. Copy always uses PNG.",
    "图片超出 WebP 尺寸限制。改存 PNG？":"This image is too large for WebP. Save as PNG instead?",
    "关于 SnipWeave":"About SnipWeave","检查更新…":"Check for Updates…","本地截图与标注":"On-device capture and annotation",
    "此版本尚未配置发布仓库，未联网。":"This build has no release repository. No connection was made.",
    "当前版本已是最新。":"SnipWeave is up to date.","发现新版本：":"New release: ","查看发布页":"View Release",
    "无法读取正式版本，请检查网络或稍后再试。":"No stable release found or GitHub is unavailable. Try again later.",
    "未注册":"Unavailable","快捷键未注册，请在偏好设置中更换或退出冲突应用。":"Shortcut unavailable. Change it in Settings or quit the conflicting app.",
    "从菜单栏的 S 图标开始，截图与识别都在本机完成。":"Use the S in the menu bar. Capture and recognition stay on your Mac.",
    "在隐私与安全性中开启屏幕录制，按系统提示重新打开应用。无需辅助功能。":"Allow screen recording in Privacy & Security, then reopen if prompted. Accessibility access is not required.",
    "框选内容，下滚拼接，上滚裁剪，结束后再编辑。":"Select content, scroll down to extend or up to trim, then finish to edit.",
    "双击复制 · ⌘S 保存 · Esc 取消":"Double-click to copy · ⌘S to save · Esc to cancel",
    "常规":"General","快捷键":"Shortcuts","工具栏":"Toolbar","截图背景":"Background","贴图":"Pin",
    "仅在本机处理":"On-device only","SnipWeave 偏好设置":"SnipWeave Settings",
    "按下新组合键，Esc 取消":"Press a shortcut or Esc to cancel.",
    "请使用 ⌘⇧、⌥ 或 ⌃ 搭配字母或数字，也可使用 F1–F12。":"Use ⌘⇧, ⌥ or ⌃ with a letter or number, or use F1–F12.",
    "已更新全局快捷键":"Global shortcuts updated.",
    "下次截图生效，识别和取色不添加背景。":"Applies to future shots. OCR, QR and color picking use the original.",
    "恢复原图":"Use Original","新贴图默认置顶":"Keep new pins on top","不透明度":"Opacity",
    "拖动图片移动，滚轮或双指缩放。右键可切换置顶、调整透明度、复制原图或保存图片。":"Drag to move. Scroll to zoom. Right-click to toggle Always on Top, adjust opacity, copy the original or save the image.",
    "恢复默认":"Restore Defaults","登录时启动 SnipWeave":"Launch SnipWeave at login","屏幕录制":"Screen Recording",
    "已授权":"Allowed","待授权":"Not allowed","系统设置…":"System Settings…","截图历史":"Capture History",
    "关闭并清空":"Off and clear","清空历史":"Clear History",
    "仅存于本次运行的内存中。退出或关闭历史会清空记录，不会删除已保存的文件。":"History stays in memory until you quit or turn it off. Saved files are never deleted.",
    "⇧⌘A / ⇧⌘S 为初始快捷键。滚动长图由你手动控制，下滚拼接，上滚裁剪。":"Defaults: ⇧⌘A / ⇧⌘S. Scroll down to extend a capture or up to trim it.",
    "点击右侧按钮，再按下新的组合键。":"Click a shortcut, then press a new key combination.",
    "区域截图":"Capture Area","滚动长截图":"Scrolling Capture","等待按键…":"Press keys…","恢复默认快捷键":"Restore Default Shortcuts",
    "编辑时：V 选择 · O 文字识别 · Q 二维码 · P 取色 · M 放大镜":"Editor: V Select · O OCR · Q QR Code · P Color Picker · M Magnifier",
    "勾选显示，使用箭头调整顺序。取消和复制始终保留。":"Check tools to show them. Use arrows to reorder. Cancel and Copy stay visible.",
    "精简布局":"Compact Layout",
    "原图":"Original","海湾":"Bay","晚霞":"Sunset","紫藤":"Lilac","石墨":"Graphite","白纸":"Paper","透明":"Clear",
    "背景":"Background","留白":"Padding","圆角":"Radius","阴影":"Shadow",
    "仅用于本次复制、保存和贴图":"Only for this capture when copied, saved or pinned.","取消":"Cancel","应用":"Apply",
    "选择":"Select","矩形":"Rectangle","圆形":"Ellipse","箭头":"Arrow","画笔":"Pen","荧光笔":"Highlighter","文字":"Text",
    "序号":"Number","马赛克":"Pixelate","放大镜":"Magnifier","颜色与粗细":"Color & Stroke","删除":"Delete",
    "撤销":"Undo","重做":"Redo","文字识别":"Recognize Text","二维码":"QR Code","取色":"Color Picker","长截图":"Scrolling Capture",
    "保存":"Save","复制":"Copy","红色":"Red","橙色":"Orange","黄色":"Yellow","绿色":"Green","蓝色":"Blue","紫色":"Purple",
    "白色":"White","黑色":"Black","细":"Thin","标准":"Regular","粗":"Thick","特粗":"Extra Thick",
    "P · 点选原图复制 HEX":"P · Click to copy HEX","M · 拖动画出 2× 放大区":"M · Drag to magnify 2×",
    "长截图请框选至少 80 × 120 点的滚动区域":"Select a scrolling area of at least 80 × 120 points.",
    "长截图将重新采集屏幕，请先撤销标注。":"Scrolling recaptures the screen. Undo your annotations first.",
    "已复制 ":"Copied "," · 取色 P":" · Color Picker P","  已复制 ":"  Copied ",
    "框选滚动内容 · 避开固定栏 · 松开后慢慢向下滚动":"Select scrolling content only · Release and scroll down slowly",
    "拖动框选 · 双击复制 · Esc 取消":"Drag to select · Double-click to copy · Esc to cancel",
    "未匹配 · 请往回滚一点":"No match · Scroll up a little","下滚拼接 · 上滚裁剪":"Down to extend · Up to trim",
    "已到起点，请向下滚动":"At top · Scroll down","已裁回首屏":"Back to first frame","裁剪失败":"Trim failed",
    "已裁掉 ":"Trimmed ","已达上限，请完成":"Limit reached · Finish now","已拼接":"Stitched",
    "回滚裁剪":"Trimming","长图预览":"Preview","仅本次运行 · 点击缩略图复制":"This session · Click a thumbnail to copy",
    "关闭历史并清空":"Turn Off and Clear History","清空本次历史":"Clear Session History","无法复制图片":"Could not copy image.",
    "拖动移动 · 滚轮缩放 · 双击适应/原大 · 右键更多":"Drag to move · Scroll to zoom · Double-click to fit or reset · Right-click for more",
    "复制原图":"Copy Original","另存为…":"Save As…","保持置顶":"Always on Top","适应屏幕":"Fit to Screen",
    "放大":"Zoom In","缩小":"Zoom Out","关闭贴图":"Close Pin",
    "正在本机识别…":"Scanning on device…","无法写入剪贴板":"Could not write to the clipboard.","返回编辑":"Edit",
    "复制全部并退出":"Copy All & Exit","识别失败，请缩小选区后重试":"Scan failed. Select a smaller area and try again.",
    "普通截图和长截图不能使用相同的组合。":"Use different shortcuts for area and scrolling captures.",
    "请选择带修饰键的字母、数字，或 F1–F12。":"Choose a modified letter or number, or F1–F12.",
    " 注册失败，可能已被占用。已保留原设置。":" may be in use. Your previous shortcuts were kept.",
    "图像转换失败":"Image conversion failed.","SnipWeave · 使用指南":"SnipWeave · Quick Guide",
    "O 文字识别   Q 二维码   P 取色   M 放大镜   ·   菜单栏可启用历史":"O OCR   Q QR   P Color   M Magnify   ·   Enable history in the menu.",
    "按 V 移动或修改标注，Delete 删除，双击空白处或回车复制。":"V to edit, Delete to remove. Double-click or press Return to copy.",
    "长截图：手动下滚拼接，上滚裁剪。预览框显示当前可见部分。":"Scroll down to extend or up to trim. Preview shows your position.",
    "在「偏好设置」中更改快捷键、工具栏、背景和贴图。":"Customize shortcuts, tools, backgrounds and pins in Settings.",
    "屏幕录制已授权":"Screen recording allowed.","首次使用请允许屏幕录制，按系统提示重新打开应用。":"Allow screen recording, then reopen SnipWeave if prompted.",
    "屏幕录制权限…":"Screen Recording…","重新注册":"Retry Shortcuts","开始截图":"Capture","（未注册）":" (unavailable)",
    "屏幕取色 · 复制 HEX":"Pick Screen Color · Copy HEX","偏好设置…":"Settings…","使用指南":"Quick Guide",
    "重新注册快捷键":"Re-register Shortcuts","登录时启动":"Launch at Login","退出 SnipWeave":"Quit SnipWeave",
    "取帧失败，正在重试…":"Capture failed. Retrying…",
    "采集中断，可编辑已截内容":"Stopped. Edit captured portion.",
    "未找到当前显示器":"Display not found.","准备中…":"Preparing…","结束并编辑":"Finish & Edit","正在完成…":"Finishing…",
    "无法合成长图，请重试":"Stitching failed. Try again."
  ]
}

func L(_ key: String) -> String {
  UILanguage.english ? UILanguage.translations[key] ?? key : key
}
