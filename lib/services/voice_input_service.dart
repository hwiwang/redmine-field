import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:uuid/uuid.dart';
import '../data/models/app_settings.dart';
import 'local_file_store.dart';

class VoiceSessionResult {
  final String text;
  final bool isFinal;

  const VoiceSessionResult({required this.text, required this.isFinal});
}

class VoiceInputService {
  final SpeechToText _speech = SpeechToText();
  final AudioRecorder _recorder = AudioRecorder();
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 45),
    ),
  );

  bool _speechInitialized = false;
  String? _preferredLocaleId;
  String? _recordingPath;
  String _recordingFilename = 'voice.m4a';
  String _recordingMimeType = 'audio/mp4';

  Future<bool> startSystemListening({
    required void Function(VoiceSessionResult result) onResult,
    required void Function(String status) onStatus,
    required void Function(String message) onError,
  }) async {
    if (!_speechInitialized) {
      final ok = await _speech.initialize(
        onStatus: onStatus,
        onError: (err) => onError(err.errorMsg),
      );
      if (!ok) {
        onError('当前设备或浏览器未启用系统语音识别服务，可在「设置 → 语音输入」中配置云端语音转写。');
        return false;
      }
      _speechInitialized = true;
      final locales = await _speech.locales();
      for (final l in locales) {
        final id = l.localeId.toLowerCase();
        if (id == 'zh_cn' || id == 'zh-cn' || id.startsWith('cmn')) {
          _preferredLocaleId = l.localeId;
          break;
        }
      }
      _preferredLocaleId ??= locales
          .where((l) => l.localeId.toLowerCase().startsWith('zh'))
          .map((l) => l.localeId)
          .firstOrNull;
    }

    await _speech.listen(
      onResult: (res) {
        onResult(
          VoiceSessionResult(
            text: res.recognizedWords.trim(),
            isFinal: res.finalResult,
          ),
        );
      },
      listenOptions: SpeechListenOptions(
        localeId: _preferredLocaleId,
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 4),
        partialResults: true,
        listenMode: ListenMode.dictation,
        cancelOnError: true,
      ),
    );
    return true;
  }

  Future<void> stopSystemListening() async {
    if (_speech.isListening) {
      await _speech.stop();
    }
  }

  Future<bool> startCloudRecording({
    required void Function(String message) onError,
  }) async {
    final granted = await _recorder.hasPermission();
    if (!granted) {
      onError('缺少麦克风录音权限，请在系统或浏览器设置中允许访问麦克风。');
      return false;
    }

    if (kIsWeb) {
      var encoder = AudioEncoder.opus;
      var filename = 'voice.webm';
      var mimeType = 'audio/webm';
      try {
        if (!await _recorder.isEncoderSupported(AudioEncoder.opus)) {
          if (await _recorder.isEncoderSupported(AudioEncoder.aacLc)) {
            encoder = AudioEncoder.aacLc;
            filename = 'voice.m4a';
            mimeType = 'audio/mp4';
          } else if (await _recorder.isEncoderSupported(AudioEncoder.wav)) {
            encoder = AudioEncoder.wav;
            filename = 'voice.wav';
            mimeType = 'audio/wav';
          }
        }
      } catch (_) {
        // Keep opus default if browser does not expose encoder probe
      }
      _recordingPath = filename;
      _recordingFilename = filename;
      _recordingMimeType = mimeType;
      await _recorder.start(
        RecordConfig(
          encoder: encoder,
          bitRate: 64000,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: filename,
      );
      return true;
    }

    final tempDir = await getTemporaryDirectory();
    final path = p.join(tempDir.path, 'voice_${const Uuid().v4()}.m4a');
    _recordingPath = path;
    _recordingFilename = p.basename(path);
    _recordingMimeType = 'audio/mp4';

    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 64000,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: path,
    );
    return true;
  }

  Future<String> stopAndTranscribeCloud(AppSettings settings) async {
    final recordedPath = await _recorder.stop() ?? _recordingPath;
    _recordingPath = null;
    if (recordedPath == null || !await LocalFileStore.exists(recordedPath)) {
      throw Exception('未检测到有效录音文件');
    }

    try {
      final apiKey = settings.cloudAsrApiKey.trim();
      if (apiKey.isEmpty) {
        throw Exception('尚未填写云端语音转写 API Key，请先在「设置」中配置。');
      }

      if (settings.cloudAsrProvider == CloudAsrProvider.gemini) {
        return await _transcribeWithGemini(recordedPath, settings);
      }
      return await _transcribeWithWhisper(recordedPath, settings);
    } finally {
      await LocalFileStore.delete(recordedPath);
    }
  }

  Future<String> _transcribeWithWhisper(
    String audioPath,
    AppSettings settings,
  ) async {
    final base = settings.cloudAsrBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final endpoint = base.endsWith('/audio/transcriptions')
        ? base
        : '$base/audio/transcriptions';

    final bytes = await LocalFileStore.readBytes(audioPath);
    final filename = kIsWeb ? _recordingFilename : p.basename(audioPath);

    final formMap = <String, dynamic>{
      'model': settings.cloudAsrModel.trim().isEmpty
          ? 'whisper-1'
          : settings.cloudAsrModel.trim(),
      'file': MultipartFile.fromBytes(
        bytes,
        filename: filename,
      ),
    };
    switch (settings.cloudAsrLanguage) {
      case CloudAsrLanguage.zhHans:
      case CloudAsrLanguage.zhHant:
        formMap['language'] = 'zh';
        break;
      case CloudAsrLanguage.en:
        formMap['language'] = 'en';
        break;
      case CloudAsrLanguage.auto:
        break;
    }
    final formData = FormData.fromMap(formMap);

    final res = await _dio.post<Map<String, dynamic>>(
      endpoint,
      data: formData,
      options: Options(
        headers: {
          'Authorization': 'Bearer ${settings.cloudAsrApiKey.trim()}',
        },
      ),
    );
    return (res.data?['text'] as String?)?.trim() ?? '';
  }

  Future<String> _transcribeWithGemini(
    String audioPath,
    AppSettings settings,
  ) async {
    final bytes = await LocalFileStore.readBytes(audioPath);
    final b64 = base64Encode(bytes);
    final mimeType = kIsWeb ? _recordingMimeType : 'audio/mp4';
    final model = settings.cloudAsrModel.trim().isEmpty
        ? 'gemini-2.5-flash'
        : settings.cloudAsrModel.trim();
    final base = settings.cloudAsrBaseUrl.trim().isEmpty
        ? 'https://generativelanguage.googleapis.com'
        : settings.cloudAsrBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final url =
        '$base/v1beta/models/$model:generateContent?key=${Uri.encodeQueryComponent(settings.cloudAsrApiKey.trim())}';

    final prompt = switch (settings.cloudAsrLanguage) {
      CloudAsrLanguage.zhHans =>
        '请将这段工程现场巡检语音精确转写为简体中文纯文本，保留设备编号和专业术语，补充必要标点，不要输出额外解释。',
      CloudAsrLanguage.zhHant =>
        '請將這段工程現場巡檢語音精確轉寫為繁體中文純文字，保留設備編號與專業術語，補充必要標點，不要輸出額外解釋。',
      CloudAsrLanguage.en =>
        'Transcribe this field inspection audio accurately into plain English text. Preserve equipment IDs and engineering terms with proper punctuation. Output only the transcript.',
      CloudAsrLanguage.auto =>
        'Transcribe this field inspection audio accurately in the spoken language as plain text. Preserve equipment IDs and engineering terms with proper punctuation. Output only the transcript.',
    };

    final res = await _dio.post<Map<String, dynamic>>(
      url,
      data: {
        'contents': [
          {
            'parts': [
              {
                'text': prompt,
              },
              {
                'inline_data': {
                  'mime_type': mimeType,
                  'data': b64,
                },
              },
            ],
          },
        ],
      },
      options: Options(headers: {'Content-Type': 'application/json'}),
    );

    final candidates = (res.data?['candidates'] as List?) ?? const [];
    if (candidates.isEmpty) return '';
    final content =
        (candidates.first as Map<String, dynamic>)['content'] as Map<String, dynamic>?;
    final parts = (content?['parts'] as List?) ?? const [];
    return parts
        .whereType<Map<String, dynamic>>()
        .map((e) => (e['text'] as String?) ?? '')
        .join()
        .trim();
  }

  Future<void> cancelAll() async {
    try {
      await _speech.cancel();
    } catch (_) {}
    try {
      if (await _recorder.isRecording()) {
        await _recorder.cancel();
      }
    } catch (_) {}
  }

  void dispose() {
    _recorder.dispose();
  }
}
