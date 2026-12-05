"""
CUDA 12.8 Whisper音频转文本脚本（带繁简转换）
环境要求：
- Python 3.13
- CUDA 12.8
- RTX 5080显卡
- faster-whisper模型
"""

import os
import sys
import warnings
from pathlib import Path
from typing import List, Optional, Tuple
import traceback

# 解决Python 3.13 Windows默认GBK编码问题
def setup_encoding():
    """配置系统编码以支持中文路径"""
    if sys.platform == 'win32':
        # 设置控制台编码为UTF-8
        sys.stdout.reconfigure(encoding='utf-8')
        sys.stderr.reconfigure(encoding='utf-8')

        # 设置文件系统编码
        if hasattr(sys, '_enablelegacywindowsfsencoding'):
            sys._enablelegacywindowsfsencoding()

        # 设置环境变量
        os.environ['PYTHONUTF8'] = '1'
        os.environ['PYTHONIOENCODING'] = 'utf-8'

setup_encoding()

try:
    from faster_whisper import WhisperModel
except ImportError as e:
    print("错误: 未安装faster-whisper")
    print("请运行: pip install faster-whisper")
    sys.exit(1)

# 检查并安装繁简转换库
try:
    import zhconv
    HAS_ZHCONV = True
except ImportError:
    print("警告: 未安装繁简转换库，将自动安装...")
    try:
        import subprocess
        subprocess.check_call([sys.executable, "-m", "pip", "install", "zhconv"])
        import zhconv
        HAS_ZHCONV = True
        print("繁简转换库安装成功")
    except:
        print("无法自动安装繁简转换库，将使用在线转换功能")
        HAS_ZHCONV = False

def setup_cuda_environment():
    """配置CUDA环境"""
    cuda_path = r"C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.8"
    if os.path.exists(cuda_path):
        os.environ['PATH'] = f"{cuda_path}\\bin;{cuda_path}\\libnvvp;{os.environ['PATH']}"
        os.environ['CUDA_HOME'] = cuda_path
    else:
        print(f"警告: 未找到CUDA 12.8路径: {cuda_path}")
        print("请确保CUDA 12.8已正确安装")

def find_audio_files(input_dir: str) -> List[Path]:
    """查找所有awb音频文件"""
    audio_extensions = {'.awb', '.wav', '.mp3', '.m4a', '.flac', '.aac', '.ogg', '.opus'}
    input_path = Path(input_dir)

    if not input_path.exists():
        raise FileNotFoundError(f"输入目录不存在: {input_dir}")

    audio_files = []
    for ext in audio_extensions:
        audio_files.extend(input_path.glob(f"*{ext}"))
        audio_files.extend(input_path.glob(f"*{ext.upper()}"))

    return sorted(audio_files)

def convert_traditional_to_simplified(text: str) -> str:
    """将繁体中文转换为简体中文"""
    if not text or not isinstance(text, str):
        return text

    # 使用zhconv库进行转换
    if HAS_ZHCONV:
        try:
            return zhconv.convert(text, 'zh-cn')
        except Exception as e:
            print(f"繁简转换警告: {e}")
            return text

    # 如果zhconv不可用，使用简单的映射表（常见字符）
    traditional_to_simple = {
        '麼': '么', '為': '为', '們': '们', '這': '这', '個': '个',
        '會': '会', '說': '说', '時': '时', '來': '来', '國': '国',
        '學': '学', '過': '过', '發': '发', '電': '电', '話': '话',
        '體': '体', '現': '现', '動': '动', '實': '实', '業': '业',
        '麼': '么', '與': '与', '於': '于', '臺': '台', '灣': '湾',
        '麼': '么', '麼': '么', '麼': '么', '麼': '么', '麼': '么',
    }

    result = []
    for char in text:
        result.append(traditional_to_simple.get(char, char))
    return ''.join(result)

def detect_and_convert_chinese(text: str, detected_language: str) -> Tuple[str, bool]:
    """
    检测并转换中文文本
    返回: (转换后的文本, 是否进行了转换)
    """
    if not text:
        return text, False

    # 如果是中文（无论是简体还是繁体），都尝试转换
    if detected_language in ['zh', 'zh-Hans', 'zh-Hant', 'yue']:
        original = text
        converted = convert_traditional_to_simplified(text)

        # 如果转换前后有变化，说明进行了转换
        if original != converted:
            return converted, True

    return text, False

def transcribe_audio(model, audio_path: Path, output_dir: Path,
                     convert_to_simplified: bool = True) -> Tuple[bool, int, int]:
    """
    转录单个音频文件
    返回: (是否成功, 总段落数, 转换段落数)
    """
    segments_converted = 0
    total_segments = 0

    try:
        print(f"正在处理: {audio_path.name}")

        # 使用faster-whisper进行转录
        segments, info = model.transcribe(
            str(audio_path),
            beam_size=5,
            vad_filter=True,  # 启用VAD过滤
            vad_parameters=dict(
                min_silence_duration_ms=500,
                threshold=0.5
            ),
            word_timestamps=False,
            language="zh"  # 指定中文，提高识别准确率
        )

        print(f"检测到语言: {info.language}, 概率: {info.language_probability:.2f}")

        # 收集所有文本
        transcriptions = []
        for segment in segments:
            total_segments += 1
            original_text = segment.text

            # 转换为简体中文
            if convert_to_simplified and info.language in ['zh', 'zh-Hans', 'zh-Hant', 'yue']:
                converted_text, was_converted = detect_and_convert_chinese(
                    original_text,
                    info.language
                )
                if was_converted:
                    segments_converted += 1
            else:
                converted_text = original_text

            transcriptions.append(converted_text)
            print(f"[{segment.start:.2f}s -> {segment.end:.2f}s]: {converted_text}")

            # 如果进行了转换，显示对比
            if original_text != converted_text:
                print(f"  转换前: {original_text}")

        # 准备输出文件名
        output_filename = audio_path.stem + ".txt"
        output_path = output_dir / output_filename

        # 确保输出目录存在
        output_dir.mkdir(parents=True, exist_ok=True)

        # 保存到文件（使用UTF-8编码）
        with open(output_path, 'w', encoding='utf-8') as f:
            f.write('\n'.join(transcriptions))

        print(f"✓ 已保存: {output_path}")
        if segments_converted > 0:
            print(f"  已转换 {segments_converted}/{total_segments} 个段落为简体中文\n")
        else:
            print()

        return True, total_segments, segments_converted

    except Exception as e:
        print(f"✗ 处理失败 {audio_path.name}: {str(e)}")
        traceback.print_exc()
        return False, total_segments, segments_converted

def main():
    # 配置路径（支持环境变量覆盖）
    input_dir = os.environ.get("AWB_INPUT_DIR", os.path.join(".", "input"))
    output_dir = os.environ.get("AWB_OUTPUT_DIR", os.path.join(".", "output"))
    model_path = os.environ.get("WHISPER_MODEL_PATH", "large-v3-turbo")

    # 是否转换为简体中文
    convert_to_simplified = True

    # 验证输入路径；若指定了本地模型目录也检查其存在性
    if not os.path.exists(input_dir):
        print(f"错误: 输入路径不存在: {input_dir}")
        return
    if (os.sep in model_path or "/" in model_path) and not os.path.exists(model_path):
        print(f"错误: 模型路径不存在: {model_path}")
        return

    # 配置CUDA环境
    setup_cuda_environment()

    # 查找音频文件
    print("正在搜索音频文件...")
    audio_files = find_audio_files(input_dir)

    if not audio_files:
        print("未找到音频文件")
        return

    print(f"找到 {len(audio_files)} 个音频文件")

    # 加载模型
    print("\n正在加载faster-whisper模型...")
    try:
        # 使用CUDA，设置计算类型为float16（RTX 5080支持）
        model = WhisperModel(
            model_path,
            device="cuda",
            compute_type="float16",  # 或 "float32" 如果遇到精度问题
            cpu_threads=4,
            num_workers=2,
            local_files_only=True  # 使用本地模型
        )
        print("模型加载成功，使用CUDA加速")
    except RuntimeError as e:
        if "CUDA" in str(e):
            print("CUDA错误，尝试使用CPU模式...")
            model = WhisperModel(
                model_path,
                device="cpu",
                compute_type="int8",
                cpu_threads=8,
                num_workers=4,
                local_files_only=True
            )
            print("模型加载成功，使用CPU模式（较慢）")
        else:
            raise

    # 处理每个文件
    print("\n开始转录音频文件...")
    print("繁简转换: 启用" if convert_to_simplified else "繁简转换: 禁用")
    print("-" * 50)

    success_count = 0
    total_segments_all = 0
    total_converted_all = 0

    for i, audio_file in enumerate(audio_files, 1):
        print(f"文件 {i}/{len(audio_files)}")
        success, segments, converted = transcribe_audio(
            model, audio_file, Path(output_dir), convert_to_simplified
        )

        if success:
            success_count += 1
            total_segments_all += segments
            total_converted_all += converted

    # 统计结果
    print("=" * 50)
    print(f"处理完成！")
    print(f"成功处理文件: {success_count}/{len(audio_files)}")
    print(f"总段落数: {total_segments_all}")
    if convert_to_simplified:
        print(f"转换为简体段落: {total_converted_all}")
    print(f"输出目录: {output_dir}")

    # 如果输出目录不存在，创建它
    Path(output_dir).mkdir(parents=True, exist_ok=True)

    # 生成处理报告
    report_path = Path(output_dir) / "processing_report.txt"
    with open(report_path, 'w', encoding='utf-8') as f:
        f.write("音频转录处理报告（繁简转换）\n")
        f.write("=" * 50 + "\n")
        f.write(f"输入目录: {input_dir}\n")
        f.write(f"输出目录: {output_dir}\n")
        f.write(f"模型路径: {model_path}\n")
        f.write(f"繁简转换: {'启用' if convert_to_simplified else '禁用'}\n")
        f.write(f"找到文件数: {len(audio_files)}\n")
        f.write(f"成功处理: {success_count}\n")
        f.write(f"失败: {len(audio_files) - success_count}\n")
        f.write(f"总段落数: {total_segments_all}\n")
        if convert_to_simplified:
            f.write(f"转换为简体段落: {total_converted_all}\n")
        f.write("\n处理文件列表:\n")
        for audio_file in audio_files:
            f.write(f"  - {audio_file.name}\n")

    print(f"处理报告已保存到: {report_path}")

if __name__ == "__main__":
    # 设置正确的编码
    if sys.platform == 'win32':
        import io
        sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='ignore')
        sys.stderr = io.TextIOWrapper(sys.stderr.buffer, encoding='utf-8', errors='ignore')

    try:
        main()
    except KeyboardInterrupt:
        print("\n用户中断")
    except Exception as e:
        print(f"程序错误: {str(e)}")
        traceback.print_exc()
        input("按Enter键退出...")