import re
import difflib
from pathlib import Path
from config import ALL_FORMATS

def validate_file_path(file_path: str) -> Path:
    """验证文件路径是否存在且格式支持"""
    path = Path(file_path)

    if not path.exists():
        raise FileNotFoundError(f"文件不存在: {file_path}")

    if path.suffix.lower() not in ALL_FORMATS:
        raise ValueError(f"不支持的文件格式: {path.suffix}\n支持的格式: {', '.join(ALL_FORMATS)}")

    return path

def format_time(seconds: float) -> str:
    """将时间格式化为 SRT 时间戳格式"""
    millisec = int((seconds - int(seconds)) * 1000)
    sec = int(seconds)
    hours = sec // 3600
    minutes = (sec % 3600) // 60
    seconds = sec % 60
    return f"{hours:02d}:{minutes:02d}:{seconds:02d},{millisec:03d}"

def srt_time_to_seconds(time_str: str) -> float:
    """将SRT时间格式转换为秒"""
    time_str = time_str.replace(',', '.')
    h, m, s = time_str.split(':')
    hours = int(h)
    minutes = int(m)
    seconds = float(s)
    return hours * 3600 + minutes * 60 + seconds

def seconds_to_srt_time(seconds: float) -> str:
    """将秒转换为SRT时间格式"""
    hours = int(seconds // 3600)
    minutes = int((seconds % 3600) // 60)
    secs = seconds % 60
    millisec = int((secs - int(secs)) * 1000)
    secs = int(secs)
    return f"{hours:02d}:{minutes:02d}:{secs:02d},{millisec:03d}"

def text_similarity(text1: str, text2: str) -> float:
    """计算两个文本的相似度（0-1之间）"""
    text1_clean = re.sub(r'[^\w\s]', '', text1.lower()).strip()
    text2_clean = re.sub(r'[^\w\s]', '', text2.lower()).strip()

    if not text1_clean or not text2_clean:
        return 0.0

    seq_matcher = difflib.SequenceMatcher(None, text1_clean, text2_clean)
    return seq_matcher.ratio()