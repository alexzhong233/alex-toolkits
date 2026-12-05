from pathlib import Path
from faster_whisper import WhisperModel

class WhisperProcessor:
    """Whisper模型处理器"""

    def __init__(self, model_path: str):
        self.model_path = model_path
        self.model = self._load_model()

    def _load_model(self):
        """加载Whisper模型"""
        try:
            model = WhisperModel(
                self.model_path,
                device="cuda",
                compute_type="float16"
            )
            print("✓ 使用GPU加速 (CUDA)")
            return model
        except Exception as e:
            print(f"✗ GPU不可用: {e}")
            try:
                model = WhisperModel(
                    self.model_path,
                    device="cpu",
                    compute_type="int8"
                )
                print("✓ 使用CPU模式")
                return model
            except Exception as e2:
                print(f"✗ 加载模型失败: {e2}")
                return None

    def transcribe(self, audio_path: Path):
        """转写音频文件"""
        if not self.model:
            return None

        print(f"正在转写音频: {audio_path.name}")
        segments, info = self.model.transcribe(
            str(audio_path),
            beam_size=5,
            vad_filter=True,
            word_timestamps=False,
            language=None
        )

        segments_list = list(segments)
        print(f"✓ 转写完成，得到 {len(segments_list)} 个音频段落")
        for segments in segments_list:
            print(f"id:{segments.id},内容：{segments.text}")
        print(f"✓ 检测到语言: {info.language}, 置信度: {info.language_probability:.2%}")

        return segments_list