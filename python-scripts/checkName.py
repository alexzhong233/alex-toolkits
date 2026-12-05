import os
import re
import sys
import zipfile
import rarfile
from collections import defaultdict

# 目标文件夹路径：支持命令行参数或环境变量，默认当前目录
source_dir = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("MOD_SOURCE_DIR", ".")

def get_numbers_from_string(s):
    """从字符串中提取数字"""
    return list(map(int, re.findall(r'\d+', s)))

def find_missing_numbers(numbers):
    """查找缺失的数字"""
    if not numbers:
        return []
    numbers = sorted(numbers)
    missing = []
    for i in range(numbers[0], numbers[-1] + 1):
        if i not in numbers:
            missing.append(i)
    return missing

def check_folder_numbers():
    """遍历压缩文件并检查文件夹中的数字"""
    all_numbers = []
    number_to_files = defaultdict(list)  # 记录数字在哪些文件中出现

    for file_name in os.listdir(source_dir):
        file_path = os.path.join(source_dir, file_name)
        file_base_name, file_ext = os.path.splitext(file_name)

        # 检查是否为 ZIP 或 RAR 文件
        if file_ext.lower() in ['.zip', '.rar']:
            try:
                # 打开压缩文件
                if file_ext.lower() == '.zip':
                    with zipfile.ZipFile(file_path, 'r') as archive:
                        file_list = archive.namelist()
                elif file_ext.lower() == '.rar':
                    with rarfile.RarFile(file_path, 'r') as archive:
                        file_list = archive.namelist()

                # 获取第一层目录
                first_level_folders = {item.split('/')[0] for item in file_list if '/' in item}

                for folder in first_level_folders:
                    # 提取压缩文件名和文件夹名中的数字
                    archive_numbers = get_numbers_from_string(file_base_name)
                    folder_numbers = get_numbers_from_string(folder)

                    # 比较数字是否相同
                    if archive_numbers != folder_numbers:
                        print(f"压缩文件名与文件夹数字不匹配: {file_name}")

                    # 记录当前文件夹的数字
                    for number in folder_numbers:
                        all_numbers.append(number)
                        number_to_files[number].append(file_name)

            except Exception as e:
                print(f"处理文件 {file_name} 时出错: {e}")

    # 检查所有数字的连贯性
    missing = find_missing_numbers(all_numbers)
    if missing:
        print(f"缺失的数字: {missing}")

    # 按顺序输出每个数字及其所在的压缩文件
    for number in sorted(set(all_numbers)):
        files = ','.join(number_to_files[number])
        print(f"{number}: {files}")

# 开始检查
check_folder_numbers()
print("检查完成。")