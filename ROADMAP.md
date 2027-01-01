# SnipWeave roadmap · 产品路线图

Local screenshot tools stay free to use without an API key. AI is optional, off by default and never a prerequisite for copying an image or running local OCR. Plans below are not release dates.

截图、标注、拼接和本地 OCR 不需要密钥。AI 默认关闭，不影响原来的用法。以下是迭代方向，不承诺发布日期。

| Version / 版本 | Scope / 方向 | Status / 进度 |
| --- | --- | --- |
| 0.9.7 | Undo Trim, multi-display Esc, frosted glass / 撤销裁剪、双屏 Esc、磨砂玻璃 | Released / 已发布 |
| 0.9.8 | Optional OpenAI Chat Completions and Claude Messages adapters, vision OCR and screenshot translation / 自带密钥、AI 识别和截图翻译 | Released / 已发布 |
| 0.9.9 | Fix the macOS 15 launch crash during OCR warm-up / 修复 macOS 15 上 OCR 预热导致的启动闪退 | Public preview / 已发布预览版 |
| 1.0.0 | Capture lifecycle, editing, export and OCR reliability / 截图会话、标注、导出与文字识别稳定性 | Stable / 正式版 |
| TBD / 未定 | Evaluate table and code extraction, then custom prompts / 根据反馈评估表格、代码提取及自定义提示词 | Proposed / 待评估 |
| Future / 后续 | Segmented export for very long captures, stitching and memory improvements / 超长图分段导出、拼接及内存优化 | Planned / 规划中 |
| Future / 后续 | Developer ID and notarization review / 评估 Developer ID 签名与公证 | Proposed / 待评估 |

## 0.9.8 acceptance criteria · 验收标准

- **Local first.** Saving a key never turns on AI OCR by default. Local errors never trigger uploads. / 配置密钥后仍默认本地识别，本地失败不自动上传。
- **Explicit AI actions.** Only send a selection for AI OCR or translation. Users can opt into AI OCR as the default. / 仅在使用 AI 识别或翻译时发送选区，可在设置中明确选择默认使用 AI 识别。
- **Credentials.** Bind a Keychain entry to the API format and endpoint. Do not follow redirects or log requests. / 密钥仅存本机钥匙串，绑定接口类型和地址，不跟随重定向，不记录请求内容。
- **Verification.** Exercise both wire formats offline, test error/cancellation paths, and distinguish simulated checks from live provider tests. / 离线验证两种接口、错误与取消流程；明确区分模拟测试和服务商实测。
