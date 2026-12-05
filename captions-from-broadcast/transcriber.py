from pathlib import Path
from audio_processor import AudioProcessor
from whisper_processor import WhisperProcessor
from srt_processor import SRTProcessor
from config import SUPPORTED_FORMATS

class MediaTranscriber:
    """媒体转录器"""

    def __init__(self, model_path: str):
        self.whisper_processor = WhisperProcessor(model_path)

    def transcribe(self, input_path: Path):
        """转录音频/视频文件，生成SRT字幕文件"""
        print(f"开始处理: {input_path.name}")

        if input_path.suffix.lower() in SUPPORTED_FORMATS['video']:
            print("从视频提取音频...")
            temp_audio_path = AudioProcessor.extract_audio_from_video(input_path)
            audio_to_transcribe = temp_audio_path
            is_temp = True
        else:
            audio_to_transcribe = input_path
            is_temp = False

        segments = self.whisper_processor.transcribe(audio_to_transcribe)

        if not segments:
            if is_temp and audio_to_transcribe.exists():
                audio_to_transcribe.unlink()
            return

        output_base = input_path.stem
        srt_output_path = input_path.parent / f"{output_base}.srt"
        SRTProcessor.save_as_srt(segments, srt_output_path)

        total_duration = sum(seg.end - seg.start for seg in segments)
        print(f"✓ 处理完成！")
        print(f"   总时长: {total_duration:.2f}秒")
        print(f"   段落数: {len(segments)}")

        if is_temp and audio_to_transcribe.exists():
            audio_to_transcribe.unlink()