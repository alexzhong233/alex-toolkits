import os
import sys
import re
import argparse
from pathlib import Path
import subprocess
from faster_whisper import WhisperModel
from pydub import AudioSegment
import difflib
from datetime import datetime

# 支持的输入格式
SUPPORTED_FORMATS = {
    'audio': ['.mp3', '.wav', '.flac', '.m4a', '.ogg', '.wma', '.aac', '.m4b', '.awb'],
    'video': ['.mp4', '.avi', '.mkv', '.mov', '.wmv', '.flv', '.webm', '.m4v'],
    'subtitle': ['.srt']
}

ALL_FORMATS = SUPPORTED_FORMATS['audio'] + SUPPORTED_FORMATS['video'] + SUPPORTED_FORMATS['subtitle']

# ========== 工具函数 ==========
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

# ========== 音频处理类 ==========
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
    def load_audio(audio_path: Path) -> tuple[AudioSegment, bool]:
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

# ========== Whisper处理器类 ==========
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
        print(f"✓ 检测到语言: {info.language}, 置信度: {info.language_probability:.2%}")

        return segments_list

# ========== SRT处理器类 ==========
class SRTProcessor:
    """SRT文件处理器"""

    @staticmethod
    def parse_srt_file(srt_path: Path):
        """解析SRT文件，返回字幕段落的列表"""
        segments = []
        with open(srt_path, 'r', encoding='utf-8') as f:
            content = f.read()

        blocks = content.strip().split('\n\n')

        for block in blocks:
            lines = block.strip().split('\n')
            if len(lines) < 3:
                continue

            time_line = lines[1]
            text_lines = lines[2:]

            if ' --> ' in time_line:
                start_str, end_str = time_line.split(' --> ')
                start_time = srt_time_to_seconds(start_str)
                end_time = srt_time_to_seconds(end_str)
                text = ' '.join(text_lines)

                segments.append({
                    'index': len(segments) + 1,
                    'start': start_time,
                    'end': end_time,
                    'text': text.strip()
                })

        return segments

    @staticmethod
    def save_as_srt(segments, output_path: Path):
        with open(output_path, 'w', encoding='utf-8') as f:
            for i, segment in enumerate(segments, 1):
                start_time = format_time(segment.start)
                end_time = format_time(segment.end)

                # 获取文本并去掉句末的中英文逗号和句号
                text = segment.text.strip()

                # 去掉句末的，。,.等标点符号
                # 可以去掉的标点列表：逗号、句号、分号、冒号等
                punctuation_to_remove = ['，', '。', ',', '.', ';', '；']

                # 循环直到文本末尾不再是要去除的标点
                while text and text[-1] in punctuation_to_remove:
                    text = text[:-1]

                # 如果去掉标点后变成了空字符串，则使用原始文本
                if not text:
                    text = segment.text.strip()

                f.write(f"{i}\n")
                f.write(f"{start_time} --> {end_time}\n")
                f.write(f"{text}\n\n")
        print(f"✓ 字幕已保存到: {output_path}")
        return output_path

    @staticmethod
    def convert_to_txt(srt_path: Path):
        """将SRT文件转换为TXT文件"""
        segments = SRTProcessor.parse_srt_file(srt_path)
        output_path = srt_path.parent / f"{srt_path.stem}.txt"

        with open(output_path, 'w', encoding='utf-8') as f:
            for segment in segments:
                f.write(segment['text'].strip() + '\n')

        print(f"✓ 已将SRT转换为TXT: {output_path}")
        return output_path

# ========== 对齐器类 ==========
class AudioSRTAligner:
    """音频与SRT对齐器"""

    def __init__(self, model_path: str):
        self.whisper_processor = WhisperProcessor(model_path)

    def align(self, srt_path: Path, audio_path: Path, similarity_threshold: float = 0.4):
        """对齐SRT字幕和音频文件"""
        print(f"开始对齐: {audio_path.name} 与 {srt_path.name}")
        print("-" * 60)

        # 解析SRT文件
        srt_segments = SRTProcessor.parse_srt_file(srt_path)
        print(f"✓ 找到 {len(srt_segments)} 个字幕段落")

        # 准备音频
        is_temp = False
        if audio_path.suffix.lower() in SUPPORTED_FORMATS['video']:
            print("从视频提取音频...")
            temp_audio_path = AudioProcessor.extract_audio_from_video(audio_path)
            is_temp = True
            actual_audio_path = temp_audio_path
        else:
            actual_audio_path = audio_path

        # 使用whisper转写音频
        whisper_segments = self.whisper_processor.transcribe(actual_audio_path)

        if not whisper_segments:
            print("✗ 音频转写失败，无法对齐")
            if is_temp and actual_audio_path.exists():
                actual_audio_path.unlink()
            return None

        # 对齐段落
        print("对齐SRT和音频段落...")
        aligned_segments = []

        for srt_seg in srt_segments:
            best_match = None
            best_similarity = 0.0

            # 在whisper段落中寻找最佳匹配
            for whisper_seg in whisper_segments:
                similarity = text_similarity(srt_seg['text'], whisper_seg.text)
                if similarity > best_similarity and similarity >= similarity_threshold:
                    best_similarity = similarity
                    best_match = whisper_seg

            if best_match:
                aligned_segments.append({
                    'index': srt_seg['index'],
                    'srt_start': srt_seg['start'],
                    'srt_end': srt_seg['end'],
                    'whisper_start': best_match.start,
                    'whisper_end': best_match.end,
                    'srt_text': srt_seg['text'],
                    'whisper_text': best_match.text,
                    'similarity': best_similarity,
                    'use_whisper': True
                })
                status = f"✓ 匹配成功 (相似度: {best_similarity:.2%})"
            else:
                aligned_segments.append({
                    'index': srt_seg['index'],
                    'srt_start': srt_seg['start'],
                    'srt_end': srt_seg['end'],
                    'whisper_start': srt_seg['start'],
                    'whisper_end': srt_seg['end'],
                    'srt_text': srt_seg['text'],
                    'whisper_text': '',
                    'similarity': 0.0,
                    'use_whisper': False
                })
                status = "✗ 未匹配 (使用SRT时间)"

            print(f"   段落 {srt_seg['index']:3d}: {status}")

        # 清理临时文件
        if is_temp and actual_audio_path.exists():
            actual_audio_path.unlink()

        return aligned_segments

    def split_by_alignment(self, srt_path: Path, audio_path: Path, similarity_threshold: float = 0.4):
        """根据对齐结果切割音频文件，只生成WAV文件"""
        aligned_segments = self.align(srt_path, audio_path, similarity_threshold)
        if not aligned_segments:
            return None

        print("切割音频...")

        # 加载音频
        audio, is_temp, temp_path = AudioProcessor.load_audio(audio_path)
        print(f"✓ 音频加载成功，时长: {len(audio)/1000:.2f}秒")

        # 创建输出目录
        output_dir = audio_path.parent / f"{audio_path.stem}_split"
        output_dir.mkdir(exist_ok=True)
        print(f"创建输出目录: {output_dir}")

        # 切割音频
        successful_cuts = 0

        for segment in aligned_segments:
            try:
                # 使用对齐后的时间戳
                if segment['use_whisper']:
                    start_ms = int(segment['whisper_start'] * 1000)
                    end_ms = int(segment['whisper_end'] * 1000)
                    time_source = "whisper"
                else:
                    start_ms = int(segment['srt_start'] * 1000)
                    end_ms = int(segment['srt_end'] * 1000)
                    time_source = "srt"

                # 创建文件名
                index_str = f"{segment['index']:03d}"
                text_preview = re.sub(r'[^\w\s]', '', segment['srt_text'])[:20].strip()
                if not text_preview:
                    text_preview = f"segment_{index_str}"

                output_path = output_dir / f"{index_str}_{text_preview}.wav"

                # 切割并保存音频
                if AudioProcessor.cut_and_save_audio(audio, start_ms, end_ms, output_path):
                    successful_cuts += 1
                    if segment['use_whisper']:
                        print(f"   段落 {segment['index']:3d}: ✓ 切割成功 [{time_source}] (相似度: {segment['similarity']:.2%})")
                    else:
                        print(f"   段落 {segment['index']:3d}: ✓ 切割成功 [{time_source}]")
                else:
                    print(f"   段落 {segment['index']:3d}: ✗ 时间戳超出范围")

            except Exception as e:
                print(f"   段落 {segment['index']:3d}: ✗ 切割失败: {e}")

        # 保存报告
        self._save_split_report(aligned_segments, audio_path, output_dir)

        # 清理临时文件
        if is_temp and temp_path and temp_path.exists():
            temp_path.unlink()

        print("-" * 60)
        print(f"✓ 切割完成!")
        print(f"   成功切割: {successful_cuts}/{len(aligned_segments)} 个段落")
        print(f"   输出目录: {output_dir}")

        return output_dir

    def create_aligned_audio(self, srt_path: Path, audio_path: Path, similarity_threshold: float = 0.4,
                             preserve_silence: bool = True, add_leading_silence: bool = True):
        aligned_segments = self.align(srt_path, audio_path, similarity_threshold)
        if not aligned_segments:
            return None

        print("生成精确对齐SRT时间轴的音频...")
        print("=" * 60)

        # 加载音频
        audio, is_temp, temp_path = AudioProcessor.load_audio(audio_path)
        print(f"✓ 音频加载成功，时长: {len(audio)/1000:.2f}秒")

        # 创建输出路径
        output_path = audio_path.parent / f"{audio_path.stem}_aligned_srt.wav"

        # 创建对齐音频
        aligned_audio = AudioSegment.empty()

        # 对aligned_segments按照SRT时间排序
        sorted_segments = sorted(aligned_segments, key=lambda x: x['srt_start'])

        # 统计信息
        total_silence_added = 0
        silence_segments = 0
        whisper_count = 0
        srt_count = 0
        problems = []

        # 第一个字幕的SRT开始时间
        first_srt_start = sorted_segments[0]['srt_start']

        # 在开头添加静音以对齐第一个字幕的时间
        if add_leading_silence and first_srt_start > 0:
            leading_silence_ms = int(first_srt_start * 1000)
            silence = AudioSegment.silent(duration=leading_silence_ms)
            aligned_audio += silence
            total_silence_added += leading_silence_ms
            print(f"✓ 开头添加静音: {first_srt_start:.2f}秒")

        # 跟踪最后一个片段的结束时间
        last_end_time = first_srt_start

        for i, segment in enumerate(sorted_segments):
            segment_index = segment['index']
            srt_start = segment['srt_start']
            srt_end = segment['srt_end']

            try:
                # 使用对齐后的时间戳
                if segment['use_whisper']:
                    start_ms = int(segment['whisper_start'] * 1000)
                    end_ms = int(segment['whisper_end'] * 1000)
                    time_source = "whisper"
                    whisper_count += 1
                else:
                    start_ms = int(segment['srt_start'] * 1000)
                    end_ms = int(segment['srt_end'] * 1000)
                    time_source = "srt"
                    srt_count += 1

                # 检查时间戳是否有效
                if not (0 <= start_ms < end_ms <= len(audio)):
                    problems.append(f"段落 {segment_index}: 时间戳超出范围 (start: {start_ms}ms, end: {end_ms}ms, audio_len: {len(audio)}ms)")
                    # 跳过这个段落
                    continue

                # 计算与上一个片段之间的空白
                if i > 0 and preserve_silence:
                    srt_gap = srt_start - last_end_time

                    if srt_gap > 0.1:  # 大于0.1秒的空白才添加
                        gap_ms = int(srt_gap * 1000)
                        silence = AudioSegment.silent(duration=gap_ms)
                        aligned_audio += silence
                        total_silence_added += gap_ms
                        silence_segments += 1
                        if gap_ms > 100:  # 大于100ms的空白才显示
                            print(f"   段落 {segment_index:3d}: 添加 {srt_gap:.2f}秒空白")
                    elif srt_gap < -0.1:  # 重叠超过0.1秒的问题
                        problems.append(f"段落 {segment_index}: 与上一段落重叠 {-srt_gap:.2f}秒")

                # 切割音频片段
                audio_segment = audio[start_ms:end_ms]
                aligned_audio += audio_segment

                # 更新最后的结束时间
                last_end_time = srt_end

                if segment['use_whisper']:
                    # 计算时长差异
                    whisper_duration = segment['whisper_end'] - segment['whisper_start']
                    srt_duration = segment['srt_end'] - segment['srt_start']
                    duration_diff = whisper_duration - srt_duration

                    print(f"   段落 {segment_index:3d}: ✓ [{time_source}] 时长: {whisper_duration:.2f}秒 (相似度: {segment['similarity']:.2%})")
                    if abs(duration_diff) > 0.1:
                        print(f"       (SRT时长: {srt_duration:.2f}秒, 差异: {duration_diff:+.2f}秒)")
                else:
                    print(f"   段落 {segment_index:3d}: ✓ [{time_source}]")

            except Exception as e:
                problems.append(f"段落 {segment_index}: 处理失败: {e}")
                print(f"   段落 {segment_index:3d}: ✗ 处理失败: {e}")

        # 保存对齐音频
        try:
            aligned_audio.export(str(output_path), format="wav", parameters=["-ac", "1", "-ar", "16000"])

            # 生成详细报告
            self._save_alignment_report(sorted_segments, problems, audio, aligned_audio,
                                        whisper_count, srt_count, silence_segments,
                                        total_silence_added, output_path)

        except Exception as e:
            print(f"✗ 保存对齐音频失败: {e}")
            return None

        # 清理临时文件
        if is_temp and temp_path and temp_path.exists():
            temp_path.unlink()

        return output_path

    def _save_alignment_report(self, segments, problems, original_audio, aligned_audio,
                               whisper_count, srt_count, silence_segments,
                               total_silence_added, output_path: Path):
        """保存对齐音频的详细报告"""
        report_path = output_path.parent / f"{output_path.stem}_report.txt"

        with open(report_path, 'w', encoding='utf-8') as f:
            f.write("=" * 60 + "\n")
            f.write("SRT时间轴对齐报告\n")
            f.write("=" * 60 + "\n\n")

            f.write(f"生成的音频: {output_path.name}\n")
            f.write(f"处理时间: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}\n\n")

            # 基本统计
            f.write("基本统计:\n")
            f.write("-" * 40 + "\n")
            f.write(f"原音频时长: {len(original_audio)/1000:.2f}秒\n")
            f.write(f"对齐音频时长: {len(aligned_audio)/1000:.2f}秒\n")

            # 字幕段落统计
            f.write(f"\n字幕段落统计:\n")
            f.write("-" * 40 + "\n")
            f.write(f"总段落数: {len(segments)}\n")
            f.write(f"Whisper对齐: {whisper_count} ({whisper_count/len(segments):.1%})\n")
            f.write(f"SRT原始时间: {srt_count} ({srt_count/len(segments):.1%})\n")

            if whisper_count > 0:
                avg_similarity = sum(seg['similarity'] for seg in segments if seg['use_whisper']) / whisper_count
                f.write(f"平均相似度: {avg_similarity:.2%}\n")

            # 空白统计
            f.write(f"\n空白处理统计:\n")
            f.write("-" * 40 + "\n")
            f.write(f"添加的空白段落: {silence_segments}\n")
            f.write(f"总空白时长: {total_silence_added/1000:.2f}秒\n")

            # 时长对比
            f.write(f"\n时长对比:\n")
            f.write("-" * 40 + "\n")

            # 计算SRT总时长
            srt_start = min(seg['srt_start'] for seg in segments)
            srt_end = max(seg['srt_end'] for seg in segments)
            srt_duration = srt_end - srt_start
            f.write(f"SRT总时长: {srt_duration:.2f}秒\n")
            f.write(f"生成音频时长: {len(aligned_audio)/1000:.2f}秒\n")
            f.write(f"时长差异: {abs(len(aligned_audio)/1000 - srt_duration):.2f}秒\n")

            # 问题列表
            if problems:
                f.write(f"\n处理中的问题:\n")
                f.write("-" * 40 + "\n")
                for problem in problems:
                    f.write(f"  - {problem}\n")

            # 详细段落信息
            f.write(f"\n详细段落信息:\n")
            f.write("=" * 60 + "\n")

            for seg in segments:
                f.write(f"\n段落 {seg['index']}:\n")
                f.write(f"  SRT时间: {seconds_to_srt_time(seg['srt_start'])} --> {seconds_to_srt_time(seg['srt_end'])}\n")
                f.write(f"  SRT时长: {seg['srt_end'] - seg['srt_start']:.2f}秒\n")
                f.write(f"  SRT文本: {seg['srt_text'][:50]}" + ("..." if len(seg['srt_text']) > 50 else "") + "\n")

                if seg['use_whisper']:
                    f.write(f"  Whisper时间: {seconds_to_srt_time(seg['whisper_start'])} --> {seconds_to_srt_time(seg['whisper_end'])}\n")
                    f.write(f"  Whisper时长: {seg['whisper_end'] - seg['whisper_start']:.2f}秒\n")
                    f.write(f"  Whisper文本: {seg['whisper_text'][:50]}" + ("..." if len(seg['whisper_text']) > 50 else "") + "\n")
                    f.write(f"  相似度: {seg['similarity']:.2%}\n")
                    f.write(f"  使用: Whisper对齐\n")
                else:
                    f.write(f"  使用: SRT原始时间\n")

                f.write(f"  -" + "-" * 40 + "\n")

        print(f"✓ 对齐音频已保存: {output_path}")
        print(f"✓ 详细报告已保存: {report_path}")
        print(f"✓ 对齐音频时长: {len(aligned_audio)/1000:.2f}秒")
        print(f"✓ Whisper对齐段落: {whisper_count}/{len(segments)} ({whisper_count/len(segments):.1%})")
        print(f"✓ 添加空白段落: {silence_segments}")
        print(f"✓ 总空白时长: {total_silence_added/1000:.2f}秒")

    def _save_split_report(self, aligned_segments, audio_path: Path, output_dir: Path):
        """保存对齐结果报告"""
        report_path = output_dir / "对齐报告.txt"

        with open(report_path, 'w', encoding='utf-8') as f:
            f.write("=" * 60 + "\n")
            f.write("SRT与音频对齐报告\n")
            f.write("=" * 60 + "\n\n")
            f.write(f"原文件: {audio_path.name}\n")
            f.write(f"处理时间: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}\n")
            f.write(f"总段落数: {len(aligned_segments)}\n\n")

            # 统计信息
            whisper_matches = sum(1 for seg in aligned_segments if seg['use_whisper'])
            f.write(f"匹配统计:\n")
            f.write(f"  Whisper匹配: {whisper_matches} ({whisper_matches/len(aligned_segments):.1%})\n")
            f.write(f"  SRT时间戳: {len(aligned_segments) - whisper_matches} ({(len(aligned_segments) - whisper_matches)/len(aligned_segments):.1%})\n\n")

            if whisper_matches > 0:
                avg_similarity = sum(seg['similarity'] for seg in aligned_segments if seg['use_whisper']) / whisper_matches
                f.write(f"平均相似度: {avg_similarity:.2%}\n\n")

            f.write("详细对齐信息:\n")
            f.write("-" * 60 + "\n")

            for seg in aligned_segments:
                f.write(f"\n段落 {seg['index']}:\n")
                f.write(f"  SRT文本: {seg['srt_text'][:50]}" + ("..." if len(seg['srt_text']) > 50 else "") + "\n")
                f.write(f"  SRT时间: {seconds_to_srt_time(seg['srt_start'])} --> {seconds_to_srt_time(seg['srt_end'])}\n")
                f.write(f"  SRT时长: {seg['srt_end'] - seg['srt_start']:.2f}秒\n")

                if seg['use_whisper']:
                    f.write(f"  Whisper文本: {seg['whisper_text'][:50]}" + ("..." if len(seg['whisper_text']) > 50 else "") + "\n")
                    f.write(f"  Whisper时间: {seconds_to_srt_time(seg['whisper_start'])} --> {seconds_to_srt_time(seg['whisper_end'])}\n")
                    f.write(f"  Whisper时长: {seg['whisper_end'] - seg['whisper_start']:.2f}秒\n")
                    f.write(f"  相似度: {seg['similarity']:.2%}\n")
                    f.write(f"  使用时间戳: Whisper\n")
                else:
                    f.write(f"  Whisper匹配: 未匹配\n")
                    f.write(f"  使用时间戳: SRT\n")

        print(f"   对齐报告: {report_path}")

# ========== 媒体转录器 ==========
class MediaTranscriber:
    """媒体转录器"""

    def __init__(self, model_path: str):
        self.whisper_processor = WhisperProcessor(model_path)

    def transcribe(self, input_path: Path):
        """转录音频/视频文件，生成SRT字幕文件"""
        print(f"开始处理: {input_path.name}")

        # 准备音频
        if input_path.suffix.lower() in SUPPORTED_FORMATS['video']:
            print("从视频提取音频...")
            temp_audio_path = AudioProcessor.extract_audio_from_video(input_path)
            audio_to_transcribe = temp_audio_path
            is_temp = True
        else:
            audio_to_transcribe = input_path
            is_temp = False

        # 转写音频
        segments = self.whisper_processor.transcribe(audio_to_transcribe)

        if not segments:
            if is_temp and audio_to_transcribe.exists():
                audio_to_transcribe.unlink()
            return

        # 生成SRT文件
        output_base = input_path.stem
        srt_output_path = input_path.parent / f"{output_base}.srt"
        SRTProcessor.save_as_srt(segments, srt_output_path)

        # 显示统计信息
        total_duration = sum(seg.end - seg.start for seg in segments)
        print(f"✓ 处理完成！")
        print(f"   总时长: {total_duration:.2f}秒")
        print(f"   段落数: {len(segments)}")

        # 清理临时文件
        if is_temp and audio_to_transcribe.exists():
            audio_to_transcribe.unlink()

# ========== 主处理器 ==========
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

# ========== 主程序 ==========
def main():
    parser = argparse.ArgumentParser(description='音视频处理和字幕工具',
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('input_file', nargs='?', help='输入的文件路径（可选）')
    parser.add_argument('--model', default=r'.\faster-whisper-large-v3-turbo',
                        help='faster-whisper 模型路径')
    parser.add_argument('--split-srt', help='SRT字幕文件路径（用于音频切割）')
    parser.add_argument('--split-audio', help='音频文件路径（用于切割）')
    parser.add_argument('--align-srt', help='SRT字幕文件路径（用于音频对齐）')
    parser.add_argument('--align-audio', help='音频文件路径（用于对齐）')
    parser.add_argument('--threshold', type=float, default=0.4,
                        help='文本相似度阈值 (0-1)')

    args = parser.parse_args()

    # 检查模型路径
    if not os.path.exists(args.model):
        print(f"错误: 模型路径不存在: {args.model}")
        sys.exit(1)

    # 创建主处理器
    processor = MainProcessor(args.model)

    # 处理命令行参数
    if args.split_srt and args.split_audio:
        try:
            srt_path = validate_file_path(args.split_srt)
            if srt_path.suffix.lower() != '.srt':
                print(f"错误: 文件不是SRT格式: {srt_path.suffix}")
                sys.exit(1)

            audio_path = validate_file_path(args.split_audio)
            if audio_path.suffix.lower() not in SUPPORTED_FORMATS['audio'] + SUPPORTED_FORMATS['video']:
                print(f"错误: 文件不是音频/视频格式: {audio_path.suffix}")
                sys.exit(1)

            processor.aligner.split_by_alignment(srt_path, audio_path, args.threshold)
            sys.exit(0)

        except (FileNotFoundError, ValueError) as e:
            print(f"错误: {e}")
            sys.exit(1)

    if args.align_srt and args.align_audio:
        try:
            srt_path = validate_file_path(args.align_srt)
            if srt_path.suffix.lower() != '.srt':
                print(f"错误: 文件不是SRT格式: {srt_path.suffix}")
                sys.exit(1)

            audio_path = validate_file_path(args.align_audio)
            if audio_path.suffix.lower() not in SUPPORTED_FORMATS['audio'] + SUPPORTED_FORMATS['video']:
                print(f"错误: 文件不是音频/视频格式: {audio_path.suffix}")
                sys.exit(1)

            processor.aligner.create_aligned_audio(srt_path, audio_path, args.threshold)
            sys.exit(0)

        except (FileNotFoundError, ValueError) as e:
            print(f"错误: {e}")
            sys.exit(1)

    # 如果有命令行参数，直接处理
    if args.input_file:
        try:
            input_path = validate_file_path(args.input_file)
            processor.process_file(input_path)
        except (FileNotFoundError, ValueError) as e:
            print(f"错误: {e}")
            sys.exit(1)
    else:
        interactive_mode(processor)

def interactive_mode(processor: MainProcessor):
    """交互式模式"""
    print("=" * 60)
    print("音视频处理和字幕工具")
    print("=" * 60)
    print("支持的音视频格式: " + ", ".join(SUPPORTED_FORMATS['audio'] + SUPPORTED_FORMATS['video']))
    print("支持的字幕格式: " + ", ".join(SUPPORTED_FORMATS['subtitle']))
    print("-" * 60)
    print("功能说明:")
    print("1. 输入音视频文件 -> 自动转写为SRT字幕")
    print("2. 输入SRT文件 -> 可选择转换为TXT、切割音频或对齐音频")
    print("-" * 60)

    while True:
        try:
            file_path = input("\n请输入文件路径 (或输入 'q' 退出): ").strip().strip('"').strip("'")

            if file_path.lower() in ['q', 'quit', 'exit']:
                print("程序退出")
                break

            if not file_path:
                continue

            input_path = validate_file_path(file_path)
            processor.process_file(input_path)

            print("\n" + "-" * 40)
            continue_input = input("是否继续处理其他文件? (y/n): ").strip().lower()
            if continue_input not in ['y', 'yes', '是']:
                print("感谢使用!")
                break

        except (FileNotFoundError, ValueError) as e:
            print(f"错误: {e}")
        except KeyboardInterrupt:
            print("\n\n程序被用户中断")
            break
        except Exception as e:
            print(f"发生未知错误: {e}")

if __name__ == "__main__":
    main()