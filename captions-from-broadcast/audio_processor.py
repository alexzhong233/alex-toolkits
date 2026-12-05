from pathlib import Path
import subprocess
from pydub import AudioSegment
from config import SUPPORTED_FORMATS

class AudioProcessor:
    """音频处理类，处理音频提取和保存"""

    @staticmethod
    def extract_audio_from_video(video_path: Path, output_format: str = "wav") -> Path:
        """从视频文件中提取音频"""
        audio_path = video_path.parent / f"{video_path.stem}_temp_audio.{output_format}"

        cmd = [
            'ffmpeg', '-i', str(video_path),
            '-ac', '1',  # 单声道
            '-ar', '16000',  # 16kHz采样率
            '-vn',  # 不提取视频
            '-y',  # 覆盖输出文件
            str(audio_path)
        ]

        result = subprocess.run(cmd, capture_output=True, text=True)
        if result.returncode != 0:
            raise Exception(f"音频提取失败: {result.stderr}")

        return audio_path

    @staticmethod
    def load_audio(audio_path: Path) -> tuple[AudioSegment, bool, Path]:
        """加载音频文件，如果是视频则先提取音频"""
        is_temp = False
        temp_path = None

        if audio_path.suffix.lower() in SUPPORTED_FORMATS['video']:
            temp_path = AudioProcessor.extract_audio_from_video(audio_path, "wav")
            audio = AudioSegment.from_wav(str(temp_path))
            is_temp = True
        else:
            audio = AudioSegment.from_file(str(audio_path))

        return audio, is_temp, temp_path

    @staticmethod
    def cut_and_save_audio(audio: AudioSegment, start_ms: int, end_ms: int, output_path: Path):
        """切割并保存音频片段"""
        if 0 <= start_ms < end_ms <= len(audio):
            audio_segment = audio[start_ms:end_ms]
            audio_segment.export(str(output_path), format="wav", parameters=["-ac", "1", "-ar", "16000"])
            return True
        return False