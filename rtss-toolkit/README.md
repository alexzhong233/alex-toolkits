# RTSS Toolkit

两个给 [RivaTuner Statistics Server](https://www.guru3d.com/download/rtss-rivatuner-statistics-server-download/)（RTSS，MSI Afterburner 自带的那个帧率工具）补短板的小工具。

| 工具 | 解决什么 |
|---|---|
| **RTSS 添加程序** | RTSS 的 `Add` 只能一层层点目录，不支持拖拽。这个工具让你把 exe / 快捷方式直接拖进来，一键加进排除列表。 |
| **RTSS 静默模式** | 开机时 RTSS 会弹「某些组件无法挂钩，建议重启应用程序」。这个工具把 `Silent` 开关打开，不再弹。 |

两个都是一份代码、两种形态：`src/` 里是可读的 PowerShell 源码，`dist/` 里是不依赖任何外部文件的单文件 `.cmd`，也可以自己编译成 `.exe`（见 [docs/PACKAGING.md](docs/PACKAGING.md)）。

嫌麻烦的话，[Releases](../../releases) 里有编译好的 exe，下载即用。

---

## 背景：为什么要「排除」

RTSS 的工作方式是**往目标进程里注入 `RTSSHooks64.dll`，hook 住 D3D 的 Present 来画 OSD**。它用两段式设计：

1. 常驻的 `RTSSHooksLoader64.exe` 见谁钩谁，把 DLL 塞进所有加载了图形相关 API 的进程（连 `explorer`、`conhost`、`svchost` 都不放过，实测 60+ 个）
2. DLL 进去后读 profile 设置，决定要不要真的挂钩子、画不画 OSD

这个「宁可错杀一千」的模型换来的是兼容性，代价是偶尔把不该崩的进程搞崩。典型症状：Epic Games Launcher（Tauri + WebView2）启动两秒黑屏，崩溃转储里写的是 `ModuleName=RTSSHooks64.dll`、`ProcessType=browser`。

处置办法就是把有风险的程序加进 profile 并设 `EnableHooking=0`，也就是界面里的「应用程序检测级别 = 无」。

**必须说清的局限**：`EnableHooking=0` 能让 GPU 进程和渲染进程干净，但**主进程里那个 `RTSSHooks64.dll` 照样会被加载**——只是进去后不干活。没有哪个开关能做到「某个进程里完全没有这个 DLL」，唯一彻底的办法是让 RTSS 平时不运行。所以这些工具是「大幅降低风险」，不是「保证不崩」。

---

## 用法

### 拖拽添加程序

双击 `dist\RTSS-AddProgram.cmd`（或自己编的 exe）→ 弹一次 UAC → 窗口打开：

- 把 exe 或 **`.lnk` 快捷方式**拖进虚线区域，可一次多个
- 列表里绿色=已加入，黄色=已存在（勾选会重写成排除配置），灰色=待添加，红色=不是 exe
- 勾选后点「添加到 RTSS」

也可以直接把文件拖到图标上，会载入该文件。

它做的其实很简单：读一份现有的 profile 当模板（保证格式永远跟当前 RTSS 版本一致），把 `EnableHooking=0` 和 `EnableOSD=0` 写进去，落盘到 `Profiles\<程序名>.cfg`。

> 顺带一个冷知识：RTSS 的 `Profiles\Config` 里**没有** profile 清单，它按文件名按需加载 `.cfg`。所以手写配置文件是有效的，不需要动别的地方。

日志：`%LOCALAPPDATA%\RTSS-DragAdd\app.log`（GUI 版没有控制台，出问题先看这里）

### 静默模式

双击 `dist\RTSS-SilentMode.cmd`（或 exe）→ UAC → 它会：

1. 备份 `ProfileTemplates\Config` 和 `Profiles\Config`（备份名带时间戳）
2. 把 `Silent` 写成 `1`（后者没有这个键就插到 `[Settings]` 段末尾）
3. 重启 RTSS
4. 打印改后的实际值

只影响下次开机是否弹提示，不影响任何其它行为。

> 如果改完还弹，说明 RTSS 启动时刻依然早于 Windows 完成 D3D 组件注册。治本做法是在 RTSS 界面里取消「随 Windows 启动」→ 重启电脑 → 再勾回来（让系统先把 D3D 注册完）。注意给计划任务加延迟是没用的，RTSS 启动时会把它重写掉。

### 注入监控

主窗口点「注入监控…」，列出**当前被 RTSS 真正注入的进程**，按进程启动时间倒序（最近被注入的在最上面）。

它回答的是「到底哪个程序被 RTSS 挂上了、谁在显示 OSD」这个问题。要注意区分两件事：

| 现象 | 含义 |
|---|---|
| 进程里有 `RTSSHooks64.dll` | 只说明 DLL 被注入。**RTSS 会给每个新进程都灌这个 DLL**，所以几乎所有程序（连 explorer、svchost）都会命中，97% 是噪音 |
| 进程出现在 RTSS 共享内存的 APP 数组里 | RTSS **真的钩住了它**（该进程初始化了图形 API）。这才是有效注入 |

所以列表的数据源是 `RTSSSharedMemoryV2` 共享内存的 APP 数组，而不是 `tasklist /m`。实测差距很大：一台机器上加载 DLL 的有 79 个，真正被钩住的只有 7 个。

列说明：

- **状态**：`已注入 · OSD 开`（真的会看到 OSD）/ `已注入 · OSD 关` / `仅加载 DLL · 未挂钩`（噪音）/ `已排除 · 未注入` / `异常 · 已排除却已挂钩`（说明 profile 没生效，值得查）
- **OSD**：按生效配置推断（`<程序名>.cfg` 存在就用它，否则继承 `Profiles\Global`）
- **生效配置**：`独立 cfg` 表示该程序有专属配置，`继承 Global` 表示跟随全局
- **注入时间**：取进程启动时间。RTSS 在进程创建后立即注入，两者差距是毫秒级

新出现的进程绿底高亮 8 秒，退出的变灰保留 3 分钟便于对照时间线。双击任意行 = 把它加进排除列表；右键还有「打开所在目录 / 复制路径 / 结束进程」。

底部勾选框「同时显示『仅加载 DLL』的进程」默认关闭 —— 打开后会多出几十个噪音项，只在排查"为什么某个程序也被挂钩了"时才需要。

> 读共享内存不需要管理员权限，只有「加入排除列表」（写 Profiles）需要。

---

## 命令行用法

源码是普通的 PowerShell 脚本，支持无界面调用：

```powershell
# 预览会写哪些文件，不实际写入
.\src\Add-RTSSProgram.ps1 -Cli -DryRun -Files 'C:\Windows\System32\notepad.exe'

# 实际写入
.\src\Add-RTSSProgram.ps1 -Cli -Files 'C:\Program Files\SomeApp\app.exe'

# 或者用位置参数（等价）
.\src\Add-RTSSProgram.ps1 -Cli 'D:\Games\Launcher\Launcher.exe'
```

| 参数 | 说明 |
|---|---|
| `-Files` | 要处理的 exe / lnk。省略则打开窗口等待拖拽 |
| `-Cli` | 命令行模式，不开窗口 |
| `-DryRun` | 配合 `-Cli`，只预览不写入 |
| `-ProfilesOverride` | 覆盖 Profiles 目录（测试用，或 RTSS 装在非默认路径） |

**编译成 exe 之后**，开关参数要写在文件路径**后面**——ps2exe 的宿主逐 token 解析命令行，会把你写在开关后面的那个路径当成它的值：

```powershell
# ✓
RTSS-AddProgram.exe 'D:\Games\app.exe' -Cli -DryRun
# ✗ 报「无法将 String 转换为 SwitchParameter」
RTSS-AddProgram.exe -Cli -DryRun 'D:\Games\app.exe'
```

细节和另外四张打包方案见 [docs/PACKAGING.md](docs/PACKAGING.md)。

---

## 目录结构

```
rtss-toolkit/
├─ src/
│  ├─ Add-RTSSProgram.ps1      拖拽添加程序（唯一的逻辑来源）
│  └─ Set-RTSSSilentMode.ps1   静默模式
├─ dist/                        单文件 .cmd，可直接双击，无需其它文件
│  ├─ RTSS-AddProgram.cmd
│  └─ RTSS-SilentMode.cmd
├─ build/
│  ├─ make-cmd.ps1              由 src 生成 dist（源码只有一份）
│  ├─ build-exe.ps1             用 ps2exe 编译成 exe
│  └─ headers/                  cmd 头部模板（纯 ASCII，避免代码页问题）
└─ docs/
   └─ PACKAGING.md              打包成 exe 的五种办法与踩坑记录
```

## 自己构建

```powershell
# 1. 由源码重新生成单文件 cmd（会校验标记唯一性 + 内嵌脚本语法）
.\build\make-cmd.ps1 -Verify

# 2. 编译成 exe（需要 ps2exe，加 -InstallModule 自动装）
powershell.exe -ExecutionPolicy Bypass -File .\build\build-exe.ps1 -InstallModule
```

`dist` 里的 `.cmd` 不是手写的，是 `build\make-cmd.ps1` 拼出来的：cmd 头部（负责提权 + 读自身 + 执行后半段）+ 一行 `#PS-BEGIN#` 标记 + 完整源码。这样同一个 `.ps1` 既能单独跑、也能塞进 cmd 分发，改逻辑只改一处。

> 改 `build/headers/*.cmd` 时注意保持纯 ASCII。头部里如果出现 `#PS-BEGIN#` 字样会导致标记定位错位——`make-cmd.ps1` 会直接报错拦住。

## 环境要求

- Windows 10 / 11（用了 WinForms）
- Windows PowerShell 5.1（系统自带）
- RTSS 7.x，默认安装路径 `C:\Program Files (x86)\RivaTuner Statistics Server`
- 需要管理员权限（`Profiles` 在 `Program Files` 下）

RTSS 装在别处的话，改脚本顶部的 `$RtssDir`。

## 许可

[MIT](LICENSE)。自行判断风险，改配置前建议先备份 `Profiles` 目录。
