"""
Windows 全局快捷键占用检测工具
通过尝试注册热键来检测已被其他程序占用的快捷键组合，区分已占用与可用列表。

用法: python hotkey_detector.py
"""
import tkinter as tk
import ctypes

MOD_ALT      = 0x0001
MOD_CONTROL  = 0x0002
MOD_SHIFT    = 0x0004
MOD_WIN      = 0x0008

VK_MAP = [
    ('A', 0x41), ('B', 0x42), ('C', 0x43), ('D', 0x44), ('E', 0x45),
    ('F', 0x46), ('G', 0x47), ('H', 0x48), ('I', 0x49), ('J', 0x4A),
    ('K', 0x4B), ('L', 0x4C), ('M', 0x4D), ('N', 0x4E), ('O', 0x4F),
    ('P', 0x50), ('Q', 0x51), ('R', 0x52), ('S', 0x53), ('T', 0x54),
    ('U', 0x55), ('V', 0x56), ('W', 0x57), ('X', 0x58), ('Y', 0x59),
    ('Z', 0x5A),
    ('0', 0x30), ('1', 0x31), ('2', 0x32), ('3', 0x33), ('4', 0x34),
    ('5', 0x35), ('6', 0x36), ('7', 0x37), ('8', 0x38), ('9', 0x39),
    ('F1', 0x70), ('F2', 0x71), ('F3', 0x72), ('F4', 0x73), ('F5', 0x74),
    ('F6', 0x75), ('F7', 0x76), ('F8', 0x77), ('F9', 0x78), ('F10', 0x79),
    ('F11', 0x7A), ('F12', 0x7B),
    ('Left', 0x25), ('Up', 0x26), ('Right', 0x27), ('Down', 0x28),
    ('Space', 0x20), ('Tab', 0x09), ('Enter', 0x0D), ('Esc', 0x1B),
    ('Backspace', 0x08), ('Delete', 0x2E), ('Insert', 0x2D),
    ('Home', 0x24), ('End', 0x23), ('PageUp', 0x21), ('PageDown', 0x22),
    ('Numpad0', 0x60), ('Numpad1', 0x61), ('Numpad2', 0x62), ('Numpad3', 0x63),
    ('Numpad4', 0x64), ('Numpad5', 0x65), ('Numpad6', 0x66), ('Numpad7', 0x67),
    ('Numpad8', 0x68), ('Numpad9', 0x69),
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

user32 = ctypes.windll.user32


def sort_keys(keys):
    """分组排序：字母 > 数字 > F键 > 小键盘 > 其他"""
    letters = sorted([k for k in keys if len(k) == 1 and k.isalpha()])
    digits  = sorted([k for k in keys if k.isdigit()])
    funcs   = sorted([k for k in keys if k.startswith('F')])
    numpads = sorted([k for k in keys if k.startswith('Numpad')])
    others  = sorted([k for k in keys if k not in letters and k not in digits
                      and k not in funcs and k not in numpads])
    return letters + digits + funcs + numpads + others


def detect():
    """检测所有快捷键组合，返回 {mod_name: [已占用键名]}"""
    print("=" * 70)
    print("  Windows 全局快捷键占用检测工具")
    total = len(MOD_COMBOS) * len(VK_MAP)
    print(f"  共检测 {len(MOD_COMBOS)} x {len(VK_MAP)} = {total} 个快捷键组合")
    print("=" * 70)
    print()
    print("正在扫描，请稍候...")

    root = tk.Tk()
    root.withdraw()
    root.update()

    hwnd = root.winfo_id()
    results = {}
    hid = 1

    for mod, mod_name in MOD_COMBOS:
        occupied = []
        for key_name, vk_code in VK_MAP:
            root.update()
            if user32.RegisterHotKey(hwnd, hid, mod, vk_code):
                user32.UnregisterHotKey(hwnd, hid)
            else:
                occupied.append(key_name)
            hid += 1

            if hid % 100 == 0:
                pct = (hid - 1) * 100 // total
                print(f"\r  进度: {hid-1}/{total} ({pct}%)", end="", flush=True)

        results[mod_name] = occupied

    root.destroy()
    print(f"\r  检测完成: {total}/{total} 个组合。\n")
    return results


def report(results):
    """输出检测报告"""
    total_all = len(MOD_COMBOS) * len(VK_MAP)
    total_occ = sum(len(v) for v in results.values())

    print("=" * 70)
    print(f"  已被占用的全局快捷键: {total_occ} 个")
    print(f"  可用的全局快捷键:     {total_all - total_occ} 个")
    print("=" * 70)

    # 已占用
    if total_occ > 0:
        print("\n已占用的快捷键：")
        print("-" * 70)
        for mod_name, occ in results.items():
            if not occ:
                continue
            keys = sort_keys(occ)
            print(f"\n  [{mod_name}] ({len(keys)} 个)")
            for i in range(0, len(keys), 15):
                print(f"    {', '.join(keys[i:i+15])}")

    # 可用
    print("\n" + "-" * 70)
    print("可用的快捷键：")
    print("-" * 70)
    for mod, mod_name in MOD_COMBOS:
        occ_set = set(results.get(mod_name, []))
        free = [k for k, _ in VK_MAP if k not in occ_set]
        keys = sort_keys(free)
        if keys:
            print(f"\n  [{mod_name}] ({len(keys)} 个)")
            for i in range(0, len(keys), 15):
                print(f"    {', '.join(keys[i:i+15])}")

    print("\n" + "-" * 70)
    print("说明：")
    print("  • 已占用：其他程序注册的全局热键，新程序无法再注册")
    print("  • 可用  ：当前未被占用的组合，可安全注册使用")
    print("  • 应用内快捷键（如 Chrome Ctrl+T）不属于全局热键，不在此列")
    print("  • 系统保留键（Ctrl+Alt+Del）可能检测不到")
    print("-" * 70)


def main():
    results = detect()
    report(results)


if __name__ == "__main__":
    main()