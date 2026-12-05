import os
import sys
import zipfile
import rarfile
import shutil

# 源文件夹和目标文件夹：支持命令行参数或环境变量，默认当前目录
dist_dir = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("MOD_SOURCE_DIR", ".")
target_dir = sys.argv[2] if len(sys.argv) > 2 else os.environ.get("MOD_TARGET_DIR", os.path.join(".", "extracted_png"))

# 确保目标文件夹存在
os.makedirs(target_dir, exist_ok=True)

def extract_images_from_archive(archive, file_base_name):
    """从压缩文件中提取 PNG 和 JPG 文件"""
    image_count = 0
    for item in archive.namelist():
        # 检查是否为文件夹
        if item.endswith('/'):
            continue

        # 检查是否为 PNG 或 JPG 文件
        if item.lower().endswith(('.png', '.jpg', '.jpeg')):
            ext = os.path.splitext(item)[1]
            target_file_name = f"{file_base_name}_{image_count}{ext}"
            target_file_path = os.path.join(target_dir, target_file_name)

            # 解压并复制文件
            with archive.open(item) as source_file:
                with open(target_file_path, 'wb') as target_file:
                    shutil.copyfileobj(source_file, target_file)

            image_count += 1

def scan_directory(directory):
    """递归扫描文件夹中的压缩文件"""
    for file_name in os.listdir(directory):
        file_path = os.path.join(directory, file_name)
        file_base_name, file_ext = os.path.splitext(file_name)

        # 如果是文件夹，递归扫描
        if os.path.isdir(file_path):
            scan_directory(file_path)
            continue

        # 检查是否为 ZIP 或 RAR 文件
        if file_ext.lower() in ['.zip', '.rar']:
            archive = None
            try:
                # 打开压缩文件
                if file_ext.lower() == '.zip':
                    archive = zipfile.ZipFile(file_path, 'r')
                elif file_ext.lower() == '.rar':
                    archive = rarfile.RarFile(file_path, 'r')

                # 提取图片
                extract_images_from_archive(archive, file_base_name)

            except Exception as e:
                print(f"处理文件 {file_name} 时出错: {e}")
            finally:
                if archive:
                    archive.close()

# 开始扫描
scan_directory(dist_dir)
print("扫描和复制完成。")