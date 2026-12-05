# alex-toolkits

个人桌面小工具与日常脚本合集。

## 收录列表

| 目录 | 技术栈 | 说明 |
|---|---|---|
| [`rtss-toolkit/`](./rtss-toolkit) | PowerShell / C# Wrapper | RivaTuner Statistics Server 辅助工具：拖拽将程序加入排除列表、隐藏开机「无法挂钩」提示 |
| [`hotkey-detector/`](./hotkey-detector) | Python / PyInstaller | Windows 全局快捷键冲突检测与分析工具 |
| [`lingmindutest/`](./lingmindutest) | HTML / CSS / Vanilla JS | 浏览器鼠标灵敏度与 DPI 校准测试工具 |
| [`lua-collect/`](./lua-collect) | Lua | 怪物猎人（MHR）常用 Lua 自动化小脚本合集 |
| [`python-scripts/`](./python-scripts) | Python | 日常实用批量脚本（`awb2txt.py` Whisper 音频转简体文本、`checkName.py`、`copyPng.py`、`delEmptyPlayer.py`、`rename.py`） |
| [`captions-from-broadcast/`](./captions-from-broadcast) | Python / faster-whisper | 音视频转写与广播字幕对齐生成工具（含自动模型下载、分段对齐与 SRT 处理） |

## 环境变量说明

- `python-scripts/awb2txt.py` 支持通过环境变量覆盖输入、输出和模型路径：
  - `AWB_INPUT_DIR`（默认当前目录 `./input`）
  - `AWB_OUTPUT_DIR`（默认当前目录 `./output`）
  - `WHISPER_MODEL_PATH`（默认 `large-v3-turbo`）
