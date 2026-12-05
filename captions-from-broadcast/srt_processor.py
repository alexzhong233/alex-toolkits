from pathlib import Path
from utils import srt_time_to_seconds, seconds_to_srt_time, format_time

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
                punctuation_to_remove = ['，', '。', ',', '.', ';', '；']

                while text and text[-1] in punctuation_to_remove:
                    text = text[:-1]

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