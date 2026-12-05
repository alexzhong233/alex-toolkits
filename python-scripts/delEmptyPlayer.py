import os
import sys
import zipfile

# 目标文件夹路径：支持命令行参数或环境变量，默认当前目录
target_dir = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("MOD_TARGET_DIR", ".")

# 遍历目标文件夹中的所有ZIP文件
for file_name in os.listdir(target_dir):
    file_path = os.path.join(target_dir, file_name)

    # 检查是否为ZIP文件
    if zipfile.is_zipfile(file_path):
        with zipfile.ZipFile(file_path, 'r') as zipf:
            # 获取ZIP文件中的所有文件和文件夹
            zip_contents = zipf.namelist()

            # 检查是否存在player文件夹
            player_folders = [item for item in zip_contents if item.startswith('player/')]

            # 条件1：没有player文件夹
            if not player_folders:
                zipf.close()
            os.remove(file_path)
            print(f"删除文件：{file_name}（没有player文件夹）")
            continue

        # 条件2：player文件夹存在但大小为0
        is_empty = all(zipf.getinfo(folder).file_size == 0 for folder in player_folders)
        if is_empty:
            zipf.close()
    os.remove(file_path)
    print(f"删除文件：{file_name}（player文件夹大小为0）")
