"""
快捷键冲突检测引擎
- RegisterHotKey 扫描全局热键占用
- 扫描 .lnk 快捷方式中的快捷键绑定
- 已知热键数据库匹配
"""
import os
import ctypes
import struct
import tkinter as tk
from collections import defaultdict

# ====== Windows API 常量 ======
MOD_ALT      = 0x0001
MOD_CONTROL  = 0x0002
MOD_SHIFT    = 0x0004
MOD_WIN      = 0x0008

MOD_NAMES_FLAGS = {
    MOD_ALT: "Alt", MOD_CONTROL: "Ctrl",
    MOD_SHIFT: "Shift", MOD_WIN: "Win",
}

VK_MAP = [
    ('A',0x41),('B',0x42),('C',0x43),('D',0x44),('E',0x45),('F',0x46),('G',0x47),
    ('H',0x48),('I',0x49),('J',0x4A),('K',0x4B),('L',0x4C),('M',0x4D),('N',0x4E),
    ('O',0x4F),('P',0x50),('Q',0x51),('R',0x52),('S',0x53),('T',0x54),('U',0x55),
    ('V',0x56),('W',0x57),('X',0x58),('Y',0x59),('Z',0x5A),
    ('0',0x30),('1',0x31),('2',0x32),('3',0x33),('4',0x34),
    ('5',0x35),('6',0x36),('7',0x37),('8',0x38),('9',0x39),
    ('F1',0x70),('F2',0x71),('F3',0x72),('F4',0x73),('F5',0x74),
    ('F6',0x75),('F7',0x76),('F8',0x77),('F9',0x78),('F10',0x79),
    ('F11',0x7A),('F12',0x7B),
    ('Left',0x25),('Up',0x26),('Right',0x27),('Down',0x28),
    ('Space',0x20),('Tab',0x09),('Enter',0x0D),('Esc',0x1B),
    ('Backspace',0x08),('Delete',0x2E),('Insert',0x2D),
    ('Home',0x24),('End',0x23),('PageUp',0x21),('PageDown',0x22),
    ('PrintScreen',0x2C),('ScrollLock',0x91),('Pause',0x13),
    ('Numpad0',0x60),('Numpad1',0x61),('Numpad2',0x62),('Numpad3',0x63),
    ('Numpad4',0x64),('Numpad5',0x65),('Numpad6',0x66),('Numpad7',0x67),
    ('Numpad8',0x68),('Numpad9',0x69),
    ('+',0xBB),('-',0xBD),(',',0xBC),('.',0xBE),('/',0xBF),
    (';',0xBA),('[',0xDB),(']',0xDD),('\\',0xDC),("'",0xDE),('`',0xC0),
]

MOD_COMBOS = [
    (MOD_CONTROL,                             "Ctrl"),
    (MOD_ALT,                                 "Alt"),
    (MOD_WIN,                                 "Win"),
    (MOD_SHIFT,                               "Shift"),
    (MOD_CONTROL | MOD_ALT,                   "Ctrl+Alt"),
    (MOD_CONTROL | MOD_SHIFT,                 "Ctrl+Shift"),
    (MOD_ALT | MOD_SHIFT,                     "Alt+Shift"),
    (MOD_WIN | MOD_CONTROL,                   "Win+Ctrl"),
    (MOD_WIN | MOD_ALT,                       "Win+Alt"),
    (MOD_WIN | MOD_SHIFT,                     "Win+Shift"),
    (MOD_WIN | MOD_CONTROL | MOD_ALT,         "Win+Ctrl+Alt"),
    (MOD_WIN | MOD_CONTROL | MOD_SHIFT,       "Win+Ctrl+Shift"),
    (MOD_ALT | MOD_CONTROL | MOD_SHIFT,       "Ctrl+Alt+Shift"),
]

# ====== 已知热键数据库 ======
# {(mod_flags, vk_code): "程序名 - 功能描述"}
KNOWN_HOTKEYS = {
    # Windows 系统
    (MOD_WIN, 0x44): "Windows 系统 - 显示/隐藏桌面",
    (MOD_WIN, 0x45): "Windows 系统 - 打开文件资源管理器",
    (MOD_WIN, 0x52): "Windows 系统 - 打开运行对话框",
    (MOD_WIN, 0x4C): "Windows 系统 - 锁定计算机",
    (MOD_WIN, 0x49): "Windows 系统 - 打开设置",
    (MOD_WIN, 0x41): "Windows 系统 - 打开操作中心",
    (MOD_WIN, 0x58): "Windows 系统 - 打开快速链接菜单",
    (MOD_WIN, 0x0D): "Windows 系统 - 打开讲述人",
    (MOD_WIN, 0x09): "Windows 系统 - 打开任务视图",
    (MOD_WIN, 0x2E): "Windows 系统 - 打开快速链接菜单",
    (MOD_WIN, 0x25): "Windows 系统 - 窗口贴靠左侧",
    (MOD_WIN, 0x27): "Windows 系统 - 窗口贴靠右侧",
    (MOD_WIN, 0x26): "Windows 系统 - 窗口最大化",
    (MOD_WIN, 0x28): "Windows 系统 - 窗口最小化",
    (MOD_WIN, 0x50): "Windows 系统 - 投影屏幕",
    (MOD_WIN, 0x4D): "Windows 系统 - 最小化所有窗口",
    (MOD_WIN | MOD_SHIFT, 0x4D): "Windows 系统 - 还原最小化的窗口",
    (MOD_WIN, 0x56): "Windows 系统 - 打开剪贴板历史",
    (MOD_WIN, 0x1B): "Windows 系统 - 关闭讲述人/退出",
    (MOD_WIN, 0x20): "Windows 系统 - 切换输入法/语言",
    (MOD_WIN, 0xBC): "Windows 系统 - 表情符号面板",
    (MOD_WIN, 0xBE): "Windows 系统 - 表情符号面板",
    (MOD_WIN, 0x47): "Windows 系统 - 打开游戏栏",
    (MOD_WIN, 0x48): "Windows 系统 - 打开语音输入",
    (MOD_WIN, 0x70): "Windows 系统 - 打开反馈中心",
    (MOD_WIN, 0x75): "Windows 系统 - 打开投影侧栏",
    (MOD_WIN, 0x08): "Windows 系统 - 返回桌面",
    (MOD_WIN, 0x54): "Windows 系统 - 任务栏循环",
    (MOD_WIN, 0x42): "Windows 系统 - 聚焦通知区域",
    (MOD_WIN, 0x43): "Windows 系统 - 打开 Cortana",
    (MOD_WIN, 0x4B): "Windows 系统 - 打开连接侧栏",
    (MOD_WIN, 0x21): "Windows 系统 - 放大镜 - 放大",
    (MOD_WIN, 0x22): "Windows 系统 - 放大镜 - 缩小",
    (MOD_WIN, 0x7A): "Windows 系统 - 打开游戏栏设置",
    (MOD_CONTROL, 0x1B): "Windows 系统 - 打开开始菜单",
    (MOD_CONTROL | MOD_SHIFT, 0x1B): "Windows 系统 - 打开任务管理器",
    (MOD_ALT, 0x09): "Windows 系统 - 切换窗口 (Alt+Tab)",
    (MOD_ALT | MOD_SHIFT, 0x09): "Windows 系统 - 反向切换窗口",
    (MOD_ALT, 0x70): "Windows 系统 - 系统菜单 (Alt+F4)",
    (MOD_ALT, 0x20): "Windows 系统 - 窗口系统菜单",
    (MOD_CONTROL | MOD_ALT, 0x2E): "Windows 系统 - 安全选项 (Ctrl+Alt+Del)",
    (MOD_CONTROL | MOD_ALT, 0x09): "Windows 系统 - 切换窗口 (Ctrl+Alt+Tab)",
    
    # Nvidia
    (MOD_CONTROL | MOD_ALT, 0x52): "NVIDIA GeForce Experience - 录制/回放",
    (MOD_CONTROL | MOD_ALT, 0x46): "NVIDIA GeForce Experience - 性能监控",
    (MOD_CONTROL | MOD_ALT, 0x4C): "NVIDIA GeForce Experience - 性能图层",
    (MOD_CONTROL | MOD_ALT, 0x4D): "NVIDIA GeForce Experience - 麦克风开关",
    (MOD_CONTROL | MOD_ALT, 0x4F): "NVIDIA GeForce Experience - 截图",
    (MOD_CONTROL | MOD_ALT, 0x5A): "NVIDIA GeForce Experience - 打开覆盖层",
    (MOD_CONTROL | MOD_ALT, 0x58): "NVIDIA GeForce Experience - 录制最后X分钟",
    (MOD_CONTROL | MOD_ALT, 0x54): "NVIDIA GeForce Experience - 性能HUD切换",
    (MOD_CONTROL | MOD_ALT, 0x50): "NVIDIA GeForce Experience - 截图模式",
    (MOD_CONTROL | MOD_ALT, 0x43): "NVIDIA GeForce Experience - 相机模式",
    (MOD_CONTROL | MOD_ALT, 0x41): "NVIDIA GeForce Experience - 截图到文件",
    
    # AMD
    (MOD_CONTROL | MOD_SHIFT, 0x4F): "AMD Software - 打开覆盖层",
    (MOD_CONTROL | MOD_SHIFT, 0x45): "AMD Software - 录制/回放",
    (MOD_ALT, 0x52): "AMD Software - 打开 Radeon Software",
    
    # Intel Graphics
    (MOD_CONTROL | MOD_ALT, 0x70): "Intel Graphics Command Center - 快捷键",
    
    # 常见软件
    (MOD_CONTROL | MOD_ALT, 0x44): "常见系统工具 - 自定义快捷键",
    (MOD_WIN | MOD_CONTROL, 0x44): "Windows 系统 - 创建虚拟桌面",
    (MOD_WIN | MOD_CONTROL, 0x46): "Windows 系统 - 切换虚拟桌面",
    (MOD_WIN | MOD_CONTROL, 0x25): "Windows 系统 - 切换上一个虚拟桌面",
    (MOD_WIN | MOD_CONTROL, 0x27): "Windows 系统 - 切换下一个虚拟桌面",
    (MOD_WIN | MOD_CONTROL, 0x51): "Windows 系统 - 快速助手",
    (MOD_WIN | MOD_CONTROL, 0x53): "Windows 系统 - 截图工具（新版）",
    (MOD_WIN | MOD_CONTROL, 0x4E): "Windows 系统 - 讲述人设置",
    (MOD_WIN | MOD_CONTROL, 0x4F): "Windows 系统 - 屏幕键盘",
    (MOD_WIN | MOD_CONTROL, 0x4D): "Windows 系统 - 放大镜",
    (MOD_WIN | MOD_CONTROL, 0x56): "Windows 系统 - 直接发送到蓝牙",
    (MOD_WIN | MOD_CONTROL, 0x45): "Windows 系统 - 打开表情面板",
    
    # Alt 组合
    (MOD_ALT, 0x0D): "Windows 系统 - 属性 (Alt+Enter)",
    (MOD_ALT, 0x08): "Windows 系统 - 返回 (Alt+Backspace)",
    (MOD_ALT, 0x25): "Windows 系统 - 后退 (Alt+Left)",
    (MOD_ALT, 0x27): "Windows 系统 - 前进 (Alt+Right)",
    (MOD_ALT | MOD_SHIFT, 0x52): "常见输入法 - 切换输入模式",
    (MOD_ALT | MOD_SHIFT, 0x4F): "常见输入法 - 切换全角/半角",
    
    # Shift
    (MOD_SHIFT, 0x7B): "常见程序 - 调试/控制台切换",
    
    # 微信
    (MOD_CONTROL | MOD_ALT, 0x57): "微信 - 截图/打开微信",
    
    # QQ
    (MOD_CONTROL | MOD_ALT, 0x41): "QQ/TIM - 截图 (Ctrl+Alt+A)",
    
    # 截图工具
    (MOD_WIN | MOD_SHIFT, 0x53): "Windows 系统 - 截图工具 (Win+Shift+S)",
    
    # Steam
    (MOD_SHIFT, 0x09): "Steam - 游戏内覆盖层 (Shift+Tab)",
}

def mod_flags_to_name(flags):
    """修饰键标志 -> 名称字符串"""
    parts = []
    if flags & MOD_CONTROL: parts.append("Ctrl")
    if flags & MOD_ALT: parts.append("Alt")
    if flags & MOD_SHIFT: parts.append("Shift")
    if flags & MOD_WIN: parts.append("Win")
    return "+".join(parts) if parts else "None"


def vk_to_name(vk_code):
    """虚拟键码 -> 键名"""
    for name, code in VK_MAP:
        if code == vk_code:
            return name
    return f"0x{vk_code:02X}"


def build_hotkey_str(mod, vk):
    """构建快捷键字符串"""
    return f"{mod_flags_to_name(mod)}+{vk_to_name(vk)}"


# ====== .lnk 快捷方式扫描 ======
def parse_lnk_hotkey(filepath):
    """
    解析 .lnk 文件中的快捷键字段。
    返回 (mod_flags, vk_code) 或 None
    """
    try:
        with open(filepath, 'rb') as f:
            data = f.read()
        
        # .lnk 文件的最小大小
        if len(data) < 0x4C:
            return None
        
        # 读取 Flags (offset 0x14, 4 bytes)
        flags = struct.unpack_from('<I', data, 0x14)[0]
        
        # 检查 HotKey 标志位 (bit 18)
        if not (flags & (1 << 18)):
            return None
        
        # HotKey 在 offset 0x40，4 bytes
        # 低字节 = vk_code, 高字节 = mod_flags
        hotkey_raw = struct.unpack_from('<I', data, 0x40)[0]
        vk_code = hotkey_raw & 0xFF
        mod_flags = (hotkey_raw >> 8) & 0xFF
        
        if vk_code == 0 and mod_flags == 0:
            return None
        
        return (mod_flags, vk_code)
    except Exception:
        return None


def scan_lnk_files():
    """
    扫描桌面、开始菜单中的 .lnk 文件，
    提取快捷键绑定。
    返回 {(mod, vk): ["程序名.lnk - 路径", ...]}
    """
    results = defaultdict(list)
    
    scan_dirs = [
        os.path.join(os.environ.get('USERPROFILE', ''), 'Desktop'),
        os.path.join(os.environ.get('APPDATA', ''), 'Microsoft', 'Windows', 'Start Menu'),
        os.path.join(os.environ.get('PROGRAMDATA', ''), 'Microsoft', 'Windows', 'Start Menu'),
        os.path.join(os.environ.get('APPDATA', ''), 'Microsoft', 'Internet Explorer', 'Quick Launch'),
    ]
    
    for scan_dir in scan_dirs:
        if not os.path.isdir(scan_dir):
            continue
        for root, dirs, files in os.walk(scan_dir):
            for f in files:
                if not f.lower().endswith('.lnk'):
                    continue
                fullpath = os.path.join(root, f)
                hk = parse_lnk_hotkey(fullpath)
                if hk:
                    mod, vk = hk
                    name = f.replace('.lnk', '')
                    results[(mod, vk)].append(f"{name}")
    
    return dict(results)


# ====== RegisterHotKey 扫描 ======
def scan_global_hotkeys(progress_callback=None):
    """
    通过 RegisterHotKey 扫描所有全局热键。
    返回 {(mod, vk): True/False}  (True=被占用, False=可用)
    """
    user32 = ctypes.windll.user32
    
    root = tk.Tk()
    root.withdraw()
    root.update()
    hwnd = root.winfo_id()
    
    results = {}
    hid = 1
    total = len(MOD_COMBOS) * len(VK_MAP)
    
    for mod, mod_name in MOD_COMBOS:
        for key_name, vk_code in VK_MAP:
            root.update()
            # 跳过一些明显会卡住的组合
            if mod == MOD_CONTROL and vk_code == 0x1B:  # Ctrl+Esc
                results[(mod, vk_code)] = True
                hid += 1
                continue
            if (mod & MOD_CONTROL) and (mod & MOD_ALT) and vk_code == 0x2E:  # Ctrl+Alt+Del
                results[(mod, vk_code)] = True
                hid += 1
                continue
            
            success = bool(user32.RegisterHotKey(hwnd, hid, mod, vk_code))
            if success:
                user32.UnregisterHotKey(hwnd, hid)
            
            results[(mod, vk_code)] = (not success)  # True = 被占用
            hid += 1
            
            if progress_callback and hid % 50 == 0:
                progress_callback(hid - 1, total)
    
    root.destroy()
    return results


# ====== 综合分析 ======
def full_analysis(progress_callback=None):
    """
    综合分析：
    1. RegisterHotKey 扫描
    2. 快捷方式扫描
    3. 已知热键数据库匹配
    返回 [{
        'hotkey': "Ctrl+Alt+A",
        'mod': 3, 'vk': 0x41,
        'global_occupied': True/False,
        'source': "程序名 - 描述",
        'conflict': True/False  (多个来源)
    }, ...]
    """
    if progress_callback:
        progress_callback(0, 100)
    
    # 步骤1: RegisterHotKey 扫描
    occupied = scan_global_hotkeys(
        lambda done, total: progress_callback(int(done/total*60), 100) if progress_callback else None
    )
    
    # 步骤2: 快捷方式扫描
    lnk_hotkeys = scan_lnk_files()
    
    if progress_callback:
        progress_callback(80, 100)
    
    # 步骤3: 综合分析
    results_list = []
    
    for mod, mod_name in MOD_COMBOS:
        for key_name, vk_code in VK_MAP:
            hk_str = build_hotkey_str(mod, vk_code)
            is_occupied = occupied.get((mod, vk_code), False)
            
            sources = []
            
            # 已知数据库
            if (mod, vk_code) in KNOWN_HOTKEYS:
                sources.append(KNOWN_HOTKEYS[(mod, vk_code)])
            
            # 快捷方式
            if (mod, vk_code) in lnk_hotkeys:
                for lnk_name in lnk_hotkeys[(mod, vk_code)]:
                    sources.append(f"快捷方式: {lnk_name}")
            
            # 全局占用但无来源
            if is_occupied and not sources:
                sources.append("未知程序 (全局热键已占用)")
            
            # 未被占用但快捷方式绑定了
            if not is_occupied and sources:
                # 快捷方式快捷键不影响全局热键检测
                sources.append("[注意] 快捷方式绑定但程序未运行时不占用全局热键")
            
            if not is_occupied and not sources:
                continue  # 不显示完全空闲的
            
            results_list.append({
                'hotkey': hk_str,
                'mod': mod,
                'vk': vk_code,
                'mod_name': mod_name,
                'key_name': key_name,
                'global_occupied': is_occupied,
                'sources': sources,
                'conflict': len(sources) > 1 and is_occupied,
            })
    
    if progress_callback:
        progress_callback(100, 100)
    
    return results_list


if __name__ == "__main__":
    # 简单测试
    print("测试 .lnk 扫描...")
    lnk = scan_lnk_files()
    for (mod, vk), names in lnk.items():
        print(f"  {build_hotkey_str(mod, vk)}: {names}")
    print(f"共找到 {len(lnk)} 个快捷方式快捷键绑定")