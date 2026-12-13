enum VoiceInputMode { system, cloud }

enum CloudAsrProvider { whisper, gemini }

enum AppLanguage { system, zhHans, zhHant, en }

enum CloudAsrLanguage { zhHans, zhHant, en, auto }

class AppSettings {
  final AppLanguage language;
  final bool watermarkEnabled;
  final bool watermarkShowTime;
  final bool watermarkShowProject;
  final bool watermarkShowUnit;
  final String watermarkCustomText;
  final int photoMaxDimension;
  final int photoJpegQuality;
  final VoiceInputMode voiceMode;
  final CloudAsrProvider cloudAsrProvider;
  final CloudAsrLanguage cloudAsrLanguage;
  final String cloudAsrBaseUrl;
  final String cloudAsrModel;
  final String cloudAsrApiKey;

  const AppSettings({
    this.language = AppLanguage.system,
    this.watermarkEnabled = false,
    this.watermarkShowTime = true,
    this.watermarkShowProject = true,
    this.watermarkShowUnit = true,
    this.watermarkCustomText = '',
    this.photoMaxDimension = 1600,
    this.photoJpegQuality = 82,
    this.voiceMode = VoiceInputMode.system,
    this.cloudAsrProvider = CloudAsrProvider.whisper,
    this.cloudAsrLanguage = CloudAsrLanguage.zhHans,
    this.cloudAsrBaseUrl = 'https://api.openai.com/v1',
    this.cloudAsrModel = 'whisper-1',
    this.cloudAsrApiKey = '',
  });

  AppSettings copyWith({
    AppLanguage? language,
    bool? watermarkEnabled,
    bool? watermarkShowTime,
    bool? watermarkShowProject,
    bool? watermarkShowUnit,
    String? watermarkCustomText,
    int? photoMaxDimension,
    int? photoJpegQuality,
    VoiceInputMode? voiceMode,
    CloudAsrProvider? cloudAsrProvider,
    CloudAsrLanguage? cloudAsrLanguage,
    String? cloudAsrBaseUrl,
    String? cloudAsrModel,
    String? cloudAsrApiKey,
  }) {
    return AppSettings(
      language: language ?? this.language,
      watermarkEnabled: watermarkEnabled ?? this.watermarkEnabled,
      watermarkShowTime: watermarkShowTime ?? this.watermarkShowTime,
      watermarkShowProject: watermarkShowProject ?? this.watermarkShowProject,
      watermarkShowUnit: watermarkShowUnit ?? this.watermarkShowUnit,
      watermarkCustomText: watermarkCustomText ?? this.watermarkCustomText,
      photoMaxDimension: photoMaxDimension ?? this.photoMaxDimension,
      photoJpegQuality: photoJpegQuality ?? this.photoJpegQuality,
      voiceMode: voiceMode ?? this.voiceMode,
      cloudAsrProvider: cloudAsrProvider ?? this.cloudAsrProvider,
      cloudAsrLanguage: cloudAsrLanguage ?? this.cloudAsrLanguage,
      cloudAsrBaseUrl: cloudAsrBaseUrl ?? this.cloudAsrBaseUrl,
      cloudAsrModel: cloudAsrModel ?? this.cloudAsrModel,
      cloudAsrApiKey: cloudAsrApiKey ?? this.cloudAsrApiKey,
    );
  }
}
