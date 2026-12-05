# 把 .cmd 打包成 .exe

这个仓库里交付的是单文件 `.cmd`（内部内嵌 PowerShell 脚本）。如果你想要一个真正双击即用的 `.exe`，有四条路可走，按推荐度排序。

先看对比：

| 方案 | 要不要装东西 | 产物性质 | 拖放能传参 | 是否可被还原 | 推荐度 |
|---|---|---|---|---|---|
| **A. ps2exe** | 装一个 PowerShell 模块 | 宿主 exe + 内嵌脚本 | 能 | 能（`-extract`） | ★★★★★ |
| **B. IExpress** | 系统自带 | 自解压 exe（运行时解到临时目录） | 能 | 能（解压即见） | ★★★☆ |
| **C. Bat To Exe Converter** | 装第三方软件 | 真正打包，可设图标/版本 | 能 | 视设置而定 | ★★★ |
| **D. 7-Zip / WinRAR SFX** | 已有压缩软件 | 自解压 exe | 能 | 能 | ★★ |
| **E. C# 重写** | 装 .NET SDK | 原生 exe | 能 | 不能（编译后） | 看需求 |

> 注意：这些方案做的都是「**把脚本装进 exe 外壳**」，不是把 PowerShell 编译成机器码。产物依然依赖系统里的 PowerShell 运行时（Win10/11 自带，不用管），也都能被逆向取出脚本——只想要「一个文件、能双击、图标好看」，这就够了。

---

## A. ps2exe（推荐）

作者 Markus Scholtes，MIT 协议，PowerShell Gallery 上就有。它专门做一件事：把 `.ps1` 包成 exe，支持 GUI 模式、图标、版本信息、管理员清单。

### 1. 安装模块

```powershell
Install-Module ps2exe -Scope CurrentUser -Force
```

`-Scope CurrentUser` 不需要管理员。装完可以 `Get-Help Invoke-PS2EXE -Full` 看全部参数。

### 2. 直接编译本仓库的两个脚本

仓库里带了 `build\build-exe.ps1`，它已经把这堆参数配好了：

```powershell
cd <仓库目录>
powershell.exe -ExecutionPolicy Bypass -File .\build\build-exe.ps1
```

产物在 `bin\`：

- `RTSS-AddProgram.exe` —— 无控制台的窗口程序，清单带 `requireAdministrator`
- `RTSS-SilentMode.exe` —— 控制台程序，清单带 `requireAdministrator`

### 3. 手敲的话是这样

**拖拽添加程序（GUI 版，无控制台）**

```powershell
Invoke-PS2EXE `
  -inputFile   .\src\Add-RTSSProgram.ps1 `
  -outputFile  .\bin\RTSS-AddProgram.exe `
  -title       "RTSS 添加程序" `
  -description "把程序拖进来，加入 RTSS 排除列表" `
  -product     "RTSS Toolkit" `
  -version     "1.0.0.0" `
  -noConsole `
  -STA `
  -requireAdmin
```

**静默模式（控制台版）**

```powershell
Invoke-PS2EXE `
  -inputFile   .\src\Set-RTSSSilentMode.ps1 `
  -outputFile  .\bin\RTSS-SilentMode.exe `
  -title       "RTSS 静默模式" `
  -version     "1.0.0.0" `
  -STA `
  -requireAdmin
```

### 4. 参数里必须注意的三项

| 参数 | 为什么必须 |
|---|---|
| `-STA` | WinForms 的拖放（DragDrop）和剪贴板要求单线程单元。不加可能出现「拖进去没反应」。 |
| `-requireAdmin` | 让 UAC 在启动时就弹，exe 直接以管理员跑。**不加的话**，脚本内部那段「非管理员就提权重启自己」的逻辑在编译后会失效——因为编译后的进程里拿不到可靠的自脚本路径。 |
| `-noConsole` | 只对 GUI 版加。加了 exe 才是窗口程序，不会闪一个黑框。控制台版（静默模式）千万别加。 |

另外可选的：`-iconFile <ico路径>` 换图标、`-x64` 只编 64 位、`-noOutput` / `-noError` 屏蔽输出通道。

**关于高分屏**：`-winFormsDPIAware` 能让界面在缩放屏上清晰，但它会强制生成一个同名的 `.exe.config` 放在 exe 旁边（内容就两行：`supportedRuntime v4.7` + `DpiAwareness=PerMonitorV2`）。**产物从此不是单文件**，拷走 exe 会丢掉 DPI 设置。所以 `build-exe.ps1` 默认不开，需要时加 `-DpiAware`；只想要一个文件就别开，代价是 125%/150% 缩放下界面略微发虚。

### 5. 编完怎么验证

```powershell
# 1) 窗口能不能起来（会弹 UAC）
.\bin\RTSS-AddProgram.exe

# 2) 命令行走一遍：注意把开关写在路径后面，原因见下
.\bin\RTSS-AddProgram.exe 'C:\Windows\System32\notepad.exe' -Cli -DryRun
```

**踩过的坑：开关参数必须写在文件路径后面。** ps2exe 生成的宿主是逐个 token 解析命令行的：遇到 `-Name` 会把它当成「有值参数」，把紧跟其后的那个 token 当值喂进去。所以

```powershell
# ✗ 报错：无法将值 "C:\...\notepad.exe" 转换为 SwitchParameter
RTSS-AddProgram.exe -Cli -DryRun 'C:\Windows\System32\notepad.exe'

# ✓ 正确：路径在前，开关在后
RTSS-AddProgram.exe 'C:\Windows\System32\notepad.exe' -Cli -DryRun

# ✓ 也可以：显式给布尔值
RTSS-AddProgram.exe '-Cli:$true' '-DryRun:$true' 'C:\Windows\System32\notepad.exe'
```

> GUI 版（`-noConsole`）没有控制台，命令行输出看不见——要验证 `-Cli` 就编译时加 `-Console`，或直接看日志 `%LOCALAPPDATA%\RTSS-DragAdd\app.log`。

### 6. 已知坑

- **必须在 Windows PowerShell 5.1 下编**。PowerShell 7 里跑 `Invoke-PS2EXE` 会失败（模块内部会用 `powershell.exe` 重新启动自己）。用 `powershell.exe -ExecutionPolicy Bypass -File .\build-exe.ps1`，别用 `pwsh`。
- **模块装到了 PS7 的目录**。`Install-Module` 在 PowerShell 7 里会把 ps2exe 装到 `Documents\PowerShell\Modules`，而 5.1 只认 `Documents\WindowsPowerShell\Modules`，于是 5.1 里报「未安装 ps2exe」。把整个版本目录复制过去即可：

  ```powershell
  Copy-Item "$env:USERPROFILE\Documents\PowerShell\Modules\ps2exe" `
            "$env:USERPROFILE\Documents\WindowsPowerShell\Modules\ps2exe" -Recurse
  ```

- **执行策略**。5.1 若为 `Restricted`（注册表里没有 `ExecutionPolicy` 值时的默认行为），模块即使装好也加载不了。编译时加 `-ExecutionPolicy Bypass` 即可，不用改系统设置。
- **杀软误报**。ps2exe 产物是常见误报对象（外壳 + 内嵌脚本）。自己用没问题，分发时建议签名；至少把源码摆在仓库里说明。
- **能被提取**。生成的 exe 支持保留参数 `-extract`，一条命令就能把内嵌脚本还原出来。**所以它不算「加密」**。
- **中文路径**。ps2exe 读脚本要求 UTF-8 或 UTF-16 编码；本仓库源码是 UTF-8 with BOM，正常。

---

## B. IExpress（系统自带，零安装）

`iexpress.exe` 从 Windows 2000 就在，做自解压安装包用的。副作用是启动时会先把文件解到临时目录，所以 exe 感觉稍慢，且临时文件可能被安全软件盯上。

### 步骤

1. `Win+R` → 输入 `iexpress` → 回车
2. 选 **Create new Self Extraction Directive file** → Next
3. 选 **Extract files and run an installation command** → Next
4. Package title 随便填，比如 `RTSS 添加程序` → Next
5. **Confirmation prompt** 选 `No prompt` → Next（否则每次双击先弹一个确认框）
6. **License agreement** 选 `Do not display a license` → Next
7. **Packaged files** → `Add` → 选中 `RTSS-AddProgram.cmd` → Next
8. **Install Program to Launch** 填：

   ```
   cmd.exe /c RTSS-AddProgram.cmd
   ```

   > 想支持「把文件拖到 exe 图标上传参」，这一行要改成 `cmd.exe /c RTSS-AddProgram.cmd %1 %2 %3 %4 %5`。
   > 但 IExpress 的自解压对拖放路径里的空格处理很差，**中文路径和带空格的路径经常断掉**，这也是它排第二的原因。
9. **Show window** 选 `Hidden`（cmd 窗口不会闪）
10. **Finished message** 选 `No message`
11. 最后一步点 `Browse` 指定输出 exe 路径 → Next → Next → `Finish`

产物是一个自解压 exe。双击 → 解压 → 运行 cmd → 打开窗口。

### 提升权限

IExpress **不支持**在产物里写 `requireAdministrator` 清单。所以提权只能靠脚本内部那段逻辑（本仓库的 cmd 本来就有：检测到非管理员就用 `Start-Process -Verb RunAs` 重启自己）。功能上能跑通，只是会多弹一次。

---

## C. Bat To Exe Converter（第三方，图形界面）

Fatih Kodak 写的免费小工具，`f2ko.de` 下载（认这个域名，其它站点有夹带）。

1. 打开后 `Open` 选择 `RTSS-AddProgram.cmd`
2. `Options` 里勾：
   - **Invisible application**（隐藏控制台窗口）
   - **Request administrator privileges**（要管理员）
   - **64-bit EXE**
3. `Icon` 里选一个 `.ico`
4. `Version information` 里填版本号、产品名
5. `Save as` → 指定 `RTSS-AddProgram.exe`

它的强项是能设图标和版本信息、生成的是「真打包」而不是解压到临时目录（默认用内存加载模式），比 IExpress 干净。缺点是闭源第三方工具，你机器上现在没有。

---

## D. 7-Zip / WinRAR 自解压

已经装了压缩软件的话最省事：

**7-Zip**

```powershell
# 先把 cmd 打成一个 7z
& "C:\Program Files\7-Zip\7z.exe" a -t7z payload.7z RTSS-AddProgram.cmd
# 再拼成自解压 exe（需要 7zSD.sfx 模块）
cmd /c copy /b "C:\Program Files\7-Zip\7z.sfx" + config.txt + payload.7z RTSS-AddProgram.exe
```

**WinRAR**：右键 cmd → 添加到压缩文件 → 勾选「创建自解压格式压缩文件」→ 高级自解压选项 → 设置「安装程序」为 `RTSS-AddProgram.cmd`、「静默模式」。

缺点是体积大（要看 sfx 模块）、解压痕迹明显、拖放参数传递同样不可靠。

---

## E. 真要原生编译：用 C# 重写

如果目标是**体积小、启动快、源码不可还原、杀软不误报**，那唯一正路是把逻辑改写成 C#（WinForms），用 `dotnet build` 或 `csc.exe` 出原生 exe。

工作量对这个工具来说不大——核心只有三件事：

1. `Form` + `AllowDrop = true`，`DragEnter` / `DragDrop` 事件读 `DataFormats.FileDrop`
2. 解析 `.lnk` 用 `IWshRuntimeLibrary.WshShell` 或 `Shell32` 的 `IShellLink`
3. 读一份已有的 RTSS `.cfg` 当模板，替换 `Timestamp` 行，写到 `Profiles\<exe名>.cfg`

需要注意的对应关系：

| PowerShell 版 | C# 版 |
|---|---|
| `[Windows.Forms.Form]` | `System.Windows.Forms.Form` |
| `New-Object -ComObject WScript.Shell` | `Type.GetTypeFromProgID("WScript.Shell")` 或 `IShellLink` 接口 |
| `[IO.File]::WriteAllText(..., UTF8Encoding($false))` | `File.WriteAllText(path, text, new UTF8Encoding(false))` |
| `Start-Process -Verb RunAs` | `ProcessStartInfo { Verb = "runas", UseShellExecute = true }` |
| 清单里的 requireAdministrator | `app.manifest` 的 `requestedExecutionLevel` |

单文件发布：

```powershell
dotnet publish -c Release -r win-x64 --self-contained false /p:PublishSingleFile=true
```

**但有个现实问题**：如果你机器上的安全策略禁止 `csc.exe` 和 `Add-Type`（我在这台机器上就被拦了），这条路在本机走不通，得换一台机器编，或者在 CI（GitHub Actions）里编好再下载。

---

## 打包后的常见问题

**双击后什么都不发生**
GUI 版（`-noConsole`）没有控制台，出错也看不见。先看日志：`%LOCALAPPDATA%\RTSS-DragAdd\app.log`。静默模式那个脚本是控制台版，不会静默失败。

**拖文件到 exe 图标上没反应**
两个原因：① 编译时漏了 `-STA`；② 用 IExpress / SFX 打包，外壳不支持把拖放路径透传（改用方案 A 或 C）。

**UAC 弹了但程序还是写不进 Profiles**
`Profiles` 在 `Program Files` 下，必须管理员。检查 exe 清单里是不是真带了 `requireAdministrator`：右键 exe → 属性 → 兼容性，勾了「以管理员身份运行此程序」说明清单没生效，是手动兼容性设置。

**杀软报毒**
ps2exe / Bat To Exe 的产物是典型误报对象。加白名单即可；要公开放出去就得签名。

**换机器能用吗**
能，只要目标也是 Windows 且有 PowerShell（Win10/11 默认有）。本工具的路径是写死在脚本里的 `C:\Program Files (x86)\RivaTuner Statistics Server`，RTSS 装在别处要改 `$RtssDir`。
