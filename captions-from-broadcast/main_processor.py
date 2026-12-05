from pathlib import Path
from utils import validate_file_path
from config import SUPPORTED_FORMATS
from srt_processor import SRTProcessor
from transcriber import MediaTranscriber
from aligner import AudioSRTAligner

class MainProcessor:
    """主处理器，处理文件路由"""

    def __init__(self, model_path: str):
        self.model_path = model_path
        self.transcriber = MediaTranscriber(model_path)
        self.aligner = AudioSRTAligner(model_path)

    def process_file(self, input_path: Path):
        """根据文件类型选择处理方式"""
        if input_path.suffix.lower() in SUPPORTED_FORMATS['subtitle']:
            self._process_srt_file(input_path)
        else:
            self._process_media_file(input_path)

    def _process_srt_file(self, srt_path: Path):
        """处理SRT文件"""
        print(f"检测到SRT字幕文件: {srt_path.name}")
        print("\n请选择处理方式:")
        print("1. 转换为TXT文本文件")
        print("2. 比对字幕并切割音频（使用whisper识别，生成WAV文件）")
        print("3. 将SRT与长音频对齐（生成对齐后的长音频）")

        while True:
            choice = input("请选择 (1, 2 或 3): ").strip()

            if choice == '1':
                SRTProcessor.convert_to_txt(srt_path)
                break

            elif choice in ['2', '3']:
                audio_path = input("请输入音频/视频文件路径: ").strip('"').strip("'")
                try:
                    audio_path = validate_file_path(audio_path)
                    if audio_path.suffix.lower() not in SUPPORTED_FORMATS['audio'] + SUPPORTED_FORMATS['video']:
                        print(f"错误: 文件不是音频/视频格式: {audio_path.suffix}")
                        return

                    threshold_input = input("请输入相似度阈值 (0-1, 默认0.4): ").strip()
                    threshold = float(threshold_input) if threshold_input else 0.4

                    if choice == '2':
                        self.aligner.split_by_alignment(srt_path, audio_path, threshold)
                    else:
                        self.aligner.create_aligned_audio(srt_path, audio_path, threshold)

                except (FileNotFoundError, ValueError) as e:
                    print(f"错误: {e}")
                break

            else:
                print("无效选择，请输入 1, 2 或 3")

    def _process_media_file(self, input_path: Path):
        """处理音视频文件"""
        print(f"检测到音视频文件: {input_path.name}")
        self.transcriber.transcribe(input_path)