import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';

class VoiceTextField extends ConsumerStatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? hintText;
  final int maxLines;
  final int minLines;
  final String? Function(String?)? validator;

  const VoiceTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hintText,
    this.maxLines = 4,
    this.minLines = 1,
    this.validator,
  });

  @override
  ConsumerState<VoiceTextField> createState() => _VoiceTextFieldState();
}

class _VoiceTextFieldState extends ConsumerState<VoiceTextField> {
  bool _listening = false;
  bool _transcribing = false;
  String _baseTextBeforeVoice = '';
  String _partialPreview = '';

  Future<void> _toggleVoice() async {
    if (_transcribing) return;
    final s = AppStrings.of(context);
    final settings = ref.read(appSettingsProvider);
    final voiceSvc = ref.read(voiceInputServiceProvider);

    if (_listening) {
      if (settings.voiceMode == VoiceInputMode.system) {
        await voiceSvc.stopSystemListening();
        if (mounted) setState(() => _listening = false);
      } else {
        setState(() {
          _listening = false;
          _transcribing = true;
        });
        try {
          final text = await voiceSvc.stopAndTranscribeCloud(settings);
          if (text.isNotEmpty && mounted) {
            _appendText(text);
          }
        } catch (err) {
          _showSnack(s.voiceTranscribeFailed('$err'));
        } finally {
          if (mounted) setState(() => _transcribing = false);
        }
      }
      return;
    }

    _baseTextBeforeVoice = widget.controller.text;
    _partialPreview = '';

    if (settings.voiceMode == VoiceInputMode.system) {
      final started = await voiceSvc.startSystemListening(
        onResult: (res) {
          if (!mounted) return;
          setState(() => _partialPreview = res.text);
          if (res.text.isNotEmpty) {
            final separator =
                _baseTextBeforeVoice.trim().isEmpty ? '' : ' ';
            widget.controller.text =
                '${_baseTextBeforeVoice.trimRight()}$separator${res.text}';
            widget.controller.selection = TextSelection.collapsed(
              offset: widget.controller.text.length,
            );
          }
          if (res.isFinal) {
            setState(() => _listening = false);
          }
        },
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'done' || status == 'notListening') {
            setState(() => _listening = false);
          }
        },
        onError: (msg) {
          if (!mounted) return;
          setState(() => _listening = false);
          _showSnack(s.voiceHintPrefix(msg));
        },
      );
      if (started && mounted) {
        setState(() => _listening = true);
      }
    } else {
      final started = await voiceSvc.startCloudRecording(
        onError: (msg) => _showSnack(msg),
      );
      if (started && mounted) {
        setState(() => _listening = true);
      }
    }
  }

  void _appendText(String incoming) {
    final existing = widget.controller.text.trimRight();
    final next = existing.isEmpty ? incoming : '$existing\n$incoming';
    widget.controller.text = next;
    widget.controller.selection =
        TextSelection.collapsed(offset: widget.controller.text.length);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final settings = ref.watch(appSettingsProvider);
    final modeLabel = settings.voiceMode == VoiceInputMode.cloud
        ? s.voiceModeCloudTooltip
        : s.voiceModeSystemTooltip;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: widget.controller,
          maxLines: widget.maxLines,
          minLines: widget.minLines,
          validator: widget.validator,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hintText,
            alignLabelWithHint: widget.maxLines > 1,
            border: const OutlineInputBorder(),
            suffixIcon: _transcribing
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: _listening ? s.stopVoiceTooltip : modeLabel,
                    icon: Icon(
                      _listening ? Icons.stop_circle : Icons.mic,
                      color: _listening
                          ? Colors.red
                          : Theme.of(context).colorScheme.primary,
                      size: 26,
                    ),
                    onPressed: _toggleVoice,
                  ),
          ),
        ),
        if (_listening || _transcribing)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _listening
                    ? const Color(0xFFFEF2F2)
                    : const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _listening
                      ? const Color(0xFFFECACA)
                      : const Color(0xFFBFDBFE),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _listening ? Icons.graphic_eq : Icons.cloud_upload_outlined,
                    size: 16,
                    color: _listening ? Colors.red : const Color(0xFF1D4ED8),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _transcribing
                          ? s.voiceTranscribingCloudMsg
                          : _partialPreview.isNotEmpty
                              ? s.voiceRecognizingPartial(_partialPreview)
                              : (settings.voiceMode == VoiceInputMode.cloud
                                  ? s.voiceCloudRecordingMsg
                                  : s.voiceSystemListeningMsg),
                      style: TextStyle(
                        fontSize: 12,
                        color: _listening
                            ? const Color(0xFFB91C1C)
                            : const Color(0xFF1E40AF),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
