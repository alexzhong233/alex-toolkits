# 支持的输入格式
SUPPORTED_FORMATS = {
    'audio': ['.mp3', '.wav', '.flac', '.m4a', '.ogg', '.wma', '.aac', '.m4b', '.awb'],
    'video': ['.mp4', '.avi', '.mkv', '.mov', '.wmv', '.flv', '.webm', '.m4v'],
    'subtitle': ['.srt']
}

ALL_FORMATS = SUPPORTED_FORMATS['audio'] + SUPPORTED_FORMATS['video'] + SUPPORTED_FORMATS['subtitle']

# 模型配置
MODEL_REPO = "dropbox-dash/faster-whisper-large-v3-turbo"
MODEL_MIRROR_URL = "https://hf-mirror.com"
DEFAULT_MODEL_DIR = "./faster-whisper-large-v3-turbo"
MODEL_FILES = [
    "config.json",
    "model.bin",
    "tokenizer.json",
    "vocabulary.json",
    "preprocessor_config.json"
]