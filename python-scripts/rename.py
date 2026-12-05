import os
import sys
import json
import zipfile

# 目标目录路径：支持命令行参数或环境变量，默认当前目录
base_dir = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("MOD_BASE_DIR", ".")
mod_json_path = os.path.join(base_dir, 'mod.json')

# 读取mod.json文件
with open(mod_json_path, 'r', encoding='utf-8') as f:
    mods = json.load(f)

# 遍历JSON数组
for mod in mods:
    mod_id = str(mod['id'])
    mod_name = mod['fileName']
    mod_folder_path = os.path.join(base_dir, mod_id)

    # 检查文件夹是否存在
    if os.path.isdir(mod_folder_path):
        new_folder_path = os.path.join(base_dir, mod_name)

        # 重命名文件夹
        os.rename(mod_folder_path, new_folder_path)

        # 压缩文件夹
        zip_file_path = os.path.join(base_dir, f"{mod_name}.zip")
        with zipfile.ZipFile(zip_file_path, 'w', zipfile.ZIP_DEFLATED) as zipf:
            for root, dirs, files in os.walk(new_folder_path):
                for file in files:
                    file_path = os.path.join(root, file)
                    arcname = os.path.relpath(file_path, new_folder_path)
                    zipf.write(file_path, arcname)

print("重命名和压缩完成。")