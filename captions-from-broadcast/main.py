import os
import sys
import argparse
from pathlib import Path
from config import DEFAULT_MODEL_DIR, SUPPORTED_FORMATS
from utils import validate_file_path
from downloader import download_model_if_needed
from main_processor import MainProcessor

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

def main():
    parser = argparse.ArgumentParser(description='音视频处理和字幕工具',
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('input_file', nargs='?', help='输入的文件路径（可选）')
    parser.add_argument('--model', default=DEFAULT_MODEL_DIR,
                        help='faster-whisper 模型路径')
    parser.add_argument('--split-srt', help='SRT字幕文件路径（用于音频切割）')
    parser.add_argument('--split-audio', help='音频文件路径（用于切割）')
    parser.add_argument('--align-srt', help='SRT字幕文件路径（用于音频对齐）')
    parser.add_argument('--align-audio', help='音频文件路径（用于对齐）')
    parser.add_argument('--threshold', type=float, default=0.4,
                        help='文本相似度阈值 (0-1)')
    parser.add_argument('--download-only', action='store_true',
                        help='仅下载模型，不运行其他功能')

    args = parser.parse_args()

    # 检查并下载模型
    model_path = download_model_if_needed(args.model)
    if not model_path:
        print("✗ 模型下载失败，请检查网络连接或手动下载")
        print(f"   手动下载链接: https://hf-mirror.com/dropbox-dash/faster-whisper-large-v3-turbo")
        print(f"   下载到目录: {args.model}")
        sys.exit(1)

    # 如果只下载模型，则退出
    if args.download_only:
        print("✓ 模型下载完成，程序退出")
        sys.exit(0)

    # 创建主处理器
    processor = MainProcessor(model_path)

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

if __name__ == "__main__":
    main()