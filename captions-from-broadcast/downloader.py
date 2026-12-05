import os
import subprocess
import shutil
from pathlib import Path
import requests
from tqdm import tqdm
from config import MODEL_REPO, MODEL_MIRROR_URL, MODEL_FILES

def download_model_if_needed(model_path: str) -> str:
    """检查模型是否存在，如果不存在则下载"""
    model_dir = Path(model_path)

    # 检查模型文件是否存在
    all_files_exist = all((model_dir / file).exists() for file in MODEL_FILES)

    if all_files_exist:
        print(f"✓ 模型已存在: {model_dir}")
        return str(model_dir)

    print(f"⏳ 模型不存在或文件不完整，开始下载...")
    print(f"   模型目录: {model_dir}")
    print(f"   下载源: {MODEL_MIRROR_URL}/{MODEL_REPO}")
    print("-" * 60)

    # 创建目录
    model_dir.mkdir(parents=True, exist_ok=True)

    # 检查Git是否可用
    git_available = False
    try:
        subprocess.run(['git', '--version'], capture_output=True, check=True)
        git_available = True
    except (subprocess.CalledProcessError, FileNotFoundError):
        pass

    if git_available:
        print("使用Git下载模型...")
        try:
            # 使用Git下载
            repo_url = f"{MODEL_MIRROR_URL}/{MODEL_REPO}"
            cmd = ['git', 'clone', '--depth', '1', repo_url, str(model_dir)]

            # 如果有历史版本，先清理
            if (model_dir / '.git').exists():
                shutil.rmtree(model_dir)
                model_dir.mkdir(parents=True, exist_ok=True)

            subprocess.run(cmd, check=True)
            print(f"✓ 模型下载完成!")
            return str(model_dir)
        except subprocess.CalledProcessError as e:
            print(f"✗ Git下载失败: {e}")
            print("尝试使用直接下载...")
    else:
        print("Git不可用，使用直接下载...")

    # 尝试直接下载关键文件
    try:
        downloaded_files = 0

        for file_name in MODEL_FILES:
            file_url = f"{MODEL_MIRROR_URL}/{MODEL_REPO}/resolve/main/{file_name}"
            file_path = model_dir / file_name

            print(f"正在下载: {file_name}")

            response = requests.get(file_url, stream=True, timeout=30)
            response.raise_for_status()

            total_size = int(response.headers.get('content-length', 0))

            with open(file_path, 'wb') as f, tqdm(
                    desc=file_name,
                    total=total_size,
                    unit='B',
                    unit_scale=True,
                    unit_divisor=1024,
            ) as pbar:
                for data in response.iter_content(chunk_size=8192):
                    f.write(data)
                    pbar.update(len(data))

            downloaded_files += 1
            print(f"  ✓ 下载完成: {file_path.name} ({file_path.stat().st_size / 1024 / 1024:.1f} MB)")

        if downloaded_files > 0:
            print(f"✓ 模型下载完成! ({downloaded_files}/{len(MODEL_FILES)} 个文件)")
            return str(model_dir)
        else:
            print("✗ 文件下载失败!")
            return None

    except Exception as e:
        print(f"✗ 下载失败: {e}")
        print("\n建议手动下载:")
        print(f"1. 手动下载链接: {MODEL_MIRROR_URL}/{MODEL_REPO}")
        print(f"2. 下载后放置到: {model_dir}")
        print(f"3. 确保包含以下文件: {', '.join(MODEL_FILES[:3])}...")
        return None