import re
from datetime import datetime
from pathlib import Path

from pydub import AudioSegment

from config import SUPPORTED_FORMATS
from utils import text_similarity, seconds_to_srt_time
from audio_processor import AudioProcessor
from whisper_processor import WhisperProcessor
from srt_processor import SRTProcessor

class AudioSRTAligner:
    """音频与SRT对齐器"""

    def __init__(self, model_path: str):
        self.whisper_processor = WhisperProcessor(model_path)

    def align(self, srt_path: Path, audio_path: Path, similarity_threshold: float = 0.4):
        """对齐SRT字幕和音频文件"""
        print(f"开始对齐: {audio_path.name} 与 {srt_path.name}")
        print("-" * 60)

        srt_segments = SRTProcessor.parse_srt_file(srt_path)
        print(f"✓ 找到 {len(srt_segments)} 个字幕段落")

        is_temp = False
        if audio_path.suffix.lower() in SUPPORTED_FORMATS['video']:
            print("从视频提取音频...")
            temp_audio_path = AudioProcessor.extract_audio_from_video(audio_path)
            is_temp = True
            actual_audio_path = temp_audio_path
        else:
            actual_audio_path = audio_path

        whisper_segments = self.whisper_processor.transcribe(actual_audio_path)

        if not whisper_segments:
            print("✗ 音频转写失败，无法对齐")
            if is_temp and actual_audio_path.exists():
                actual_audio_path.unlink()
            return None

        print("对齐SRT和音频段落...")
        aligned_segments = []

        for srt_seg in srt_segments:
            best_match = None
            best_similarity = 0.0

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

        if is_temp and actual_audio_path.exists():
            actual_audio_path.unlink()

        return aligned_segments

    def split_by_alignment(self, srt_path: Path, audio_path: Path, similarity_threshold: float = 0.4):
        """根据对齐结果切割音频文件，只生成WAV文件"""
        aligned_segments = self.align(srt_path, audio_path, similarity_threshold)
        if not aligned_segments:
            return None

        print("切割音频...")

        audio, is_temp, temp_path = AudioProcessor.load_audio(audio_path)
        print(f"✓ 音频加载成功，时长: {len(audio)/1000:.2f}秒")

        output_dir = audio_path.parent / f"{audio_path.stem}_split"
        output_dir.mkdir(exist_ok=True)
        print(f"创建输出目录: {output_dir}")

        successful_cuts = 0

        for segment in aligned_segments:
            try:
                if segment['use_whisper']:
                    start_ms = int(segment['whisper_start'] * 1000)
                    end_ms = int(segment['whisper_end'] * 1000)
                    time_source = "whisper"
                else:
                    start_ms = int(segment['srt_start'] * 1000)
                    end_ms = int(segment['srt_end'] * 1000)
                    time_source = "srt"

                index_str = f"{segment['index']:03d}"
                text_preview = re.sub(r'[^\w\s]', '', segment['srt_text'])[:20].strip()
                if not text_preview:
                    text_preview = f"segment_{index_str}"

                output_path = output_dir / f"{index_str}_{text_preview}.wav"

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

        self._save_split_report(aligned_segments, audio_path, output_dir)

        if is_temp and temp_path and temp_path.exists():
            temp_path.unlink()

        print("-" * 60)
        print(f"✓ 切割完成!")
        print(f"   成功切割: {successful_cuts}/{len(aligned_segments)} 个段落")
        print(f"   输出目录: {output_dir}")

        return output_dir

    def create_aligned_audio(self, srt_path: Path, audio_path: Path, similarity_threshold: float = 0.4,
                             preserve_silence: bool = True, add_leading_silence: bool = True):
        """创建对齐后的音频文件"""
        aligned_segments = self.align(srt_path, audio_path, similarity_threshold)
        if not aligned_segments:
            return None

        print("生成精确对齐SRT时间轴的音频...")
        print("=" * 60)

        audio, is_temp, temp_path = AudioProcessor.load_audio(audio_path)
        print(f"✓ 音频加载成功，时长: {len(audio)/1000:.2f}秒")

        output_path = audio_path.parent / f"{audio_path.stem}_aligned_srt.wav"

        aligned_audio = AudioSegment.empty()

        sorted_segments = sorted(aligned_segments, key=lambda x: x['srt_start'])

        total_silence_added = 0
        silence_segments = 0
        whisper_count = 0
        srt_count = 0
        problems = []

        first_srt_start = sorted_segments[0]['srt_start']

        if add_leading_silence and first_srt_start > 0:
            leading_silence_ms = int(first_srt_start * 1000)
            silence = AudioSegment.silent(duration=leading_silence_ms)
            aligned_audio += silence
            total_silence_added += leading_silence_ms
            print(f"✓ 开头添加静音: {first_srt_start:.2f}秒")

        last_end_time = first_srt_start

        for i, segment in enumerate(sorted_segments):
            segment_index = segment['index']
            srt_start = segment['srt_start']
            srt_end = segment['srt_end']

            try:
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

                if not (0 <= start_ms < end_ms <= len(audio)):
                    problems.append(f"段落 {segment_index}: 时间戳超出范围")
                    continue

                if i > 0 and preserve_silence:
                    srt_gap = srt_start - last_end_time

                    if srt_gap > 0.1:
                        gap_ms = int(srt_gap * 1000)
                        silence = AudioSegment.silent(duration=gap_ms)
                        aligned_audio += silence
                        total_silence_added += gap_ms
                        silence_segments += 1
                        if gap_ms > 100:
                            print(f"   段落 {segment_index:3d}: 添加 {srt_gap:.2f}秒空白")
                    elif srt_gap < -0.1:
                        problems.append(f"段落 {segment_index}: 与上一段落重叠 {-srt_gap:.2f}秒")

                audio_segment = audio[start_ms:end_ms]
                aligned_audio += audio_segment

                last_end_time = srt_end

                if segment['use_whisper']:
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

        try:
            aligned_audio.export(str(output_path), format="wav", parameters=["-ac", "1", "-ar", "16000"])

            self._save_alignment_report(sorted_segments, problems, audio, aligned_audio,
                                        whisper_count, srt_count, silence_segments,
                                        total_silence_added, output_path)

        except Exception as e:
            print(f"✗ 保存对齐音频失败: {e}")
            return None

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

            f.write("基本统计:\n")
            f.write("-" * 40 + "\n")
            f.write(f"原音频时长: {len(original_audio)/1000:.2f}秒\n")
            f.write(f"对齐音频时长: {len(aligned_audio)/1000:.2f}秒\n")

            f.write(f"\n字幕段落统计:\n")
            f.write("-" * 40 + "\n")
            f.write(f"总段落数: {len(segments)}\n")
            f.write(f"Whisper对齐: {whisper_count} ({whisper_count/len(segments):.1%})\n")
            f.write(f"SRT原始时间: {srt_count} ({srt_count/len(segments):.1%})\n")

            if whisper_count > 0:
                avg_similarity = sum(seg['similarity'] for seg in segments if seg['use_whisper']) / whisper_count
                f.write(f"平均相似度: {avg_similarity:.2%}\n")

            f.write(f"\n空白处理统计:\n")
            f.write("-" * 40 + "\n")
            f.write(f"添加的空白段落: {silence_segments}\n")
            f.write(f"总空白时长: {total_silence_added/1000:.2f}秒\n")

            f.write(f"\n时长对比:\n")
            f.write("-" * 40 + "\n")

            srt_start = min(seg['srt_start'] for seg in segments)
            srt_end = max(seg['srt_end'] for seg in segments)
            srt_duration = srt_end - srt_start
            f.write(f"SRT总时长: {srt_duration:.2f}秒\n")
            f.write(f"生成音频时长: {len(aligned_audio)/1000:.2f}秒\n")
            f.write(f"时长差异: {abs(len(aligned_audio)/1000 - srt_duration):.2f}秒\n")

            if problems:
                f.write(f"\n处理中的问题:\n")
                f.write("-" * 40 + "\n")
                for problem in problems:
                    f.write(f"  - {problem}\n")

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