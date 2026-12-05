"""
快捷键冲突检测工具 - GUI
"""
import tkinter as tk
from tkinter import ttk, messagebox, filedialog
import threading
import sys
import os

# 添加当前目录到路径
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from hotkey_engine import full_analysis, VK_MAP, MOD_COMBOS


class HotkeyDetectorGUI:
    def __init__(self, root):
        self.root = root
        self.root.title("快捷键冲突检测工具")
        self.root.geometry("1050x700")
        self.root.minsize(900, 500)
        
        # 样式
        style = ttk.Style()
        style.theme_use('clam')
        style.configure('Occupied.TLabel', foreground='#d32f2f')
        style.configure('Free.TLabel', foreground='#2e7d32')
        style.configure('Conflict.TLabel', foreground='#ff6d00', font=('', 9, 'bold'))
        style.configure('Title.TLabel', font=('Microsoft YaHei', 16, 'bold'))
        style.configure('Subtitle.TLabel', font=('Microsoft YaHei', 9), foreground='#666')
        
        self.results_data = []
        self.build_ui()
    
    def build_ui(self):
        # ====== 顶部标题区 ======
        header = ttk.Frame(self.root, padding=(20, 15, 20, 10))
        header.pack(fill='x')
        
        ttk.Label(header, text="快捷键冲突检测工具", style='Title.TLabel').pack(anchor='w')
        ttk.Label(header, text="检测全局热键占用、快捷方式绑定、已知软件热键冲突",
                  style='Subtitle.TLabel').pack(anchor='w', pady=(2, 0))
        
        # ====== 工具栏 ======
        toolbar = ttk.Frame(self.root, padding=(20, 5, 20, 10))
        toolbar.pack(fill='x')
        
        self.btn_scan = ttk.Button(toolbar, text="开始扫描", command=self.start_scan, width=14)
        self.btn_scan.pack(side='left', padx=(0, 10))
        
        ttk.Separator(toolbar, orient='vertical').pack(side='left', fill='y', padx=10)
        
        ttk.Label(toolbar, text="筛选:").pack(side='left', padx=(0, 5))
        
        self.filter_var = tk.StringVar(value="全部")
        self.filter_combo = ttk.Combobox(toolbar, textvariable=self.filter_var,
                                          values=["全部", "已占用", "冲突", "快捷方式绑定"],
                                          state='readonly', width=14)
        self.filter_combo.pack(side='left', padx=(0, 10))
        self.filter_combo.bind('<<ComboboxSelected>>', lambda e: self.apply_filter())
        
        ttk.Separator(toolbar, orient='vertical').pack(side='left', fill='y', padx=10)
        
        ttk.Label(toolbar, text="修饰键:").pack(side='left', padx=(0, 5))
        self.mod_filter_var = tk.StringVar(value="全部")
        mod_values = ["全部"] + [name for _, name in MOD_COMBOS]
        self.mod_combo = ttk.Combobox(toolbar, textvariable=self.mod_filter_var,
                                       values=mod_values, state='readonly', width=14)
        self.mod_combo.pack(side='left', padx=(0, 10))
        self.mod_combo.bind('<<ComboboxSelected>>', lambda e: self.apply_filter())
        
        self.btn_export = ttk.Button(toolbar, text="导出 CSV", command=self.export_csv,
                                      width=10, state='disabled')
        self.btn_export.pack(side='right', padx=(10, 0))
        
        # ====== 统计信息栏 ======
        self.stats_frame = ttk.Frame(self.root, padding=(20, 0, 20, 5))
        self.stats_frame.pack(fill='x')
        
        self.lbl_occupied = ttk.Label(self.stats_frame, text="已占用: -", style='Occupied.TLabel')
        self.lbl_occupied.pack(side='left', padx=(0, 20))
        
        self.lbl_conflict = ttk.Label(self.stats_frame, text="冲突: -", style='Conflict.TLabel')
        self.lbl_conflict.pack(side='left', padx=(0, 20))
        
        self.lbl_lnk = ttk.Label(self.stats_frame, text="快捷方式: -", foreground='#1565c0')
        self.lbl_lnk.pack(side='left', padx=(0, 20))
        
        self.lbl_total = ttk.Label(self.stats_frame, text="显示: -", foreground='#666')
        self.lbl_total.pack(side='right')
        
        # ====== 进度条 ======
        self.progress_frame = ttk.Frame(self.root, padding=(20, 0, 20, 5))
        self.progress_frame.pack(fill='x')
        self.progress = ttk.Progressbar(self.progress_frame, mode='determinate')
        self.progress.pack(fill='x')
        self.lbl_progress = ttk.Label(self.progress_frame, text="", foreground='#666')
        self.lbl_progress.pack(anchor='e')
        
        # ====== 结果表格 ======
        table_frame = ttk.Frame(self.root, padding=(20, 5, 20, 15))
        table_frame.pack(fill='both', expand=True)
        
        columns = ('hotkey', 'status', 'source', 'type')
        self.tree = ttk.Treeview(table_frame, columns=columns, show='headings',
                                  selectmode='extended')
        
        self.tree.heading('hotkey', text='快捷键组合', anchor='w')
        self.tree.heading('status', text='状态', anchor='w')
        self.tree.heading('source', text='占用程序 / 来源', anchor='w')
        self.tree.heading('type', text='类型', anchor='w')
        
        self.tree.column('hotkey', width=150, minwidth=120)
        self.tree.column('status', width=80, minwidth=60)
        self.tree.column('source', width=500, minwidth=200)
        self.tree.column('type', width=140, minwidth=100)
        
        # 滚动条
        vsb = ttk.Scrollbar(table_frame, orient='vertical', command=self.tree.yview)
        hsb = ttk.Scrollbar(table_frame, orient='horizontal', command=self.tree.xview)
        self.tree.configure(yscrollcommand=vsb.set, xscrollcommand=hsb.set)
        
        self.tree.grid(row=0, column=0, sticky='nsew')
        vsb.grid(row=0, column=1, sticky='ns')
        hsb.grid(row=1, column=0, sticky='ew')
        
        table_frame.grid_rowconfigure(0, weight=1)
        table_frame.grid_columnconfigure(0, weight=1)
        
        # 标签颜色
        self.tree.tag_configure('occupied', foreground='#d32f2f')
        self.tree.tag_configure('free', foreground='#2e7d32')
        self.tree.tag_configure('conflict', foreground='#ff6d00')
        
        # ====== 底部状态栏 ======
        self.status_bar = ttk.Label(self.root, text="就绪 - 点击「开始扫描」检测快捷键",
                                     relief='sunken', anchor='w', padding=(10, 2))
        self.status_bar.pack(side='bottom', fill='x')
    
    def start_scan(self):
        """启动扫描线程"""
        self.btn_scan.config(state='disabled', text="扫描中...")
        self.btn_export.config(state='disabled')
        self.status_bar.config(text="正在扫描全局热键和快捷方式...")
        self.tree.delete(*self.tree.get_children())
        self.results_data = []
        self.progress['value'] = 0
        self.lbl_progress.config(text="0%")
        
        thread = threading.Thread(target=self._scan_thread, daemon=True)
        thread.start()
    
    def _scan_thread(self):
        """后台扫描线程"""
        def update_progress(done, total):
            pct = int(done / total * 100) if total > 0 else 0
            self.root.after(0, lambda: self._update_progress(pct, done, total))
        
        try:
            results = full_analysis(progress_callback=update_progress)
            self.root.after(0, lambda: self._display_results(results))
        except Exception as e:
            self.root.after(0, lambda: self._scan_error(str(e)))
    
    def _update_progress(self, pct, done, total):
        self.progress['value'] = pct
        self.lbl_progress.config(text=f"{done}/{total}" if total > 0 else f"{pct}%")
    
    def _display_results(self, results):
        """显示扫描结果"""
        self.results_data = results
        self.tree.delete(*self.tree.get_children())
        
        occupied_count = 0
        conflict_count = 0
        lnk_count = 0
        
        for item in results:
            hk = item['hotkey']
            is_occ = item['global_occupied']
            sources = item['sources']
            has_conflict = item['conflict']
            
            # 状态
            if is_occ:
                status = "已占用"
                status_tag = 'occupied'
                occupied_count += 1
            else:
                status = "可用"
                status_tag = 'free'
            
            if has_conflict:
                status += " ⚠"
                conflict_count += 1
            
            # 来源
            source_text = " | ".join(sources) if sources else "未知"
            
            # 类型
            types = []
            if is_occ:
                types.append("全局热键")
            has_lnk = any('快捷方式' in s for s in sources)
            has_known = any(s in str(sources) for s in ['Windows 系统', 'NVIDIA', 'AMD', 'Intel', 'Steam', '微信', 'QQ'])
            if has_lnk:
                types.append("快捷方式")
                lnk_count += 1
            type_text = " + ".join(types) if types else "-"
            
            tag = 'conflict' if has_conflict else status_tag
            self.tree.insert('', 'end', values=(hk, status, source_text, type_text), tags=(tag,))
        
        # 更新统计
        self.lbl_occupied.config(text=f"已占用: {occupied_count}")
        self.lbl_conflict.config(text=f"冲突: {conflict_count}")
        self.lbl_lnk.config(text=f"快捷方式: {lnk_count}")
        self.lbl_total.config(text=f"显示: {len(results)} 条")
        
        self.btn_scan.config(state='normal', text="重新扫描")
        self.btn_export.config(state='normal')
        self.status_bar.config(text=f"扫描完成 - 已占用 {occupied_count} 个 | 冲突 {conflict_count} 个 | 共 {len(results)} 条结果")
        self.apply_filter()
    
    def _scan_error(self, msg):
        self.btn_scan.config(state='normal', text="开始扫描")
        self.status_bar.config(text=f"扫描出错: {msg}")
        messagebox.showerror("扫描错误", f"扫描过程中发生错误:\n{msg}")
    
    def apply_filter(self):
        """应用筛选条件"""
        filter_val = self.filter_var.get()
        mod_val = self.mod_filter_var.get()
        
        self.tree.delete(*self.tree.get_children())
        
        shown = 0
        for item in self.results_data:
            # 修饰键筛选
            if mod_val != "全部" and item['mod_name'] != mod_val:
                continue
            
            # 状态筛选
            if filter_val == "已占用" and not item['global_occupied']:
                continue
            if filter_val == "冲突" and not item['conflict']:
                continue
            if filter_val == "快捷方式绑定":
                has_lnk = any('快捷方式' in s for s in item['sources'])
                if not has_lnk:
                    continue
            
            # 重新构建显示
            hk = item['hotkey']
            is_occ = item['global_occupied']
            sources = item['sources']
            has_conflict = item['conflict']
            
            status = "已占用" if is_occ else "可用"
            if has_conflict:
                status += " ⚠"
            
            source_text = " | ".join(sources) if sources else "未知"
            
            types = []
            if is_occ:
                types.append("全局热键")
            has_lnk = any('快捷方式' in s for s in sources)
            if has_lnk:
                types.append("快捷方式")
            type_text = " + ".join(types) if types else "-"
            
            tag = 'conflict' if has_conflict else ('occupied' if is_occ else 'free')
            self.tree.insert('', 'end', values=(hk, status, source_text, type_text), tags=(tag,))
            shown += 1
        
        self.lbl_total.config(text=f"显示: {shown} 条")
    
    def export_csv(self):
        """导出为CSV"""
        if not self.results_data:
            return
        
        filepath = filedialog.asksaveasfilename(
            defaultextension='.csv',
            filetypes=[('CSV 文件', '*.csv'), ('所有文件', '*.*')],
            initialfile='快捷键检测结果.csv'
        )
        if not filepath:
            return
        
        import csv
        try:
            with open(filepath, 'w', newline='', encoding='utf-8-sig') as f:
                writer = csv.writer(f)
                writer.writerow(['快捷键', '状态', '全局占用', '来源程序', '冲突', '修饰键', '按键'])
                for item in self.results_data:
                    writer.writerow([
                        item['hotkey'],
                        '已占用' if item['global_occupied'] else '可用',
                        '是' if item['global_occupied'] else '否',
                        ' | '.join(item['sources']),
                        '是' if item['conflict'] else '否',
                        item['mod_name'],
                        item['key_name'],
                    ])
            self.status_bar.config(text=f"已导出到: {filepath}")
        except Exception as e:
            messagebox.showerror("导出失败", str(e))


def main():
    root = tk.Tk()
    app = HotkeyDetectorGUI(root)
    root.mainloop()


if __name__ == "__main__":
    main()