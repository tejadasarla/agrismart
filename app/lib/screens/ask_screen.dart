import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:go_router/go_router.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../i18n.dart';
import '../models.dart';
import '../services/api.dart';
import '../services/settings.dart';
import '../theme.dart';
import '../widgets/common.dart';

class _Message {
  final bool fromFarmer;
  final String text;
  _Message(this.fromFarmer, this.text);
}

/// Free questions to Gemini, answered with the farmer's first field and weather as context.
/// The farmer can type or speak (phone speech recognition) and listen to answers (phone voice).
class AskScreen extends StatefulWidget {
  const AskScreen({super.key});

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <_Message>[];
  List<String> _suggestions = [L.t('q1'), L.t('q2'), L.t('q3')];
  String? _fieldId;
  FarmField? _field;
  bool _hasSoilCard = false;
  bool _busy = false;

  final _speech = SpeechToText();
  final _tts = FlutterTts();
  bool _speechReady = false;
  bool _listening = false;
  int? _speaking; // index of the answer being read out

  @override
  void initState() {
    super.initState();
    _loadField();
  }

  // Answers use the first field for context; without one they are general.
  Future<void> _loadField() async {
    try {
      final fields = Api.cachedFields ?? await Api.fields();
      if (fields.isEmpty) return;
      final f = fields.first;
      final card = await Api.latestSoilTest(f.id);
      if (!mounted) return;
      setState(() {
        _field = f;
        _fieldId = f.id;
        _hasSoilCard = card != null;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _speech.cancel();
    _tts.stop();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---------- voice ----------

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    if (!_speechReady) {
      _speechReady = await _speech.initialize(
        onStatus: (status) {
          if ((status == 'done' || status == 'notListening') && mounted) setState(() => _listening = false);
        },
        onError: (_) {
          if (mounted) setState(() => _listening = false);
        },
      );
    }
    if (!_speechReady) {
      if (mounted) showSnack(context, L.t('voiceUnavailable'));
      return;
    }
    await _tts.stop();
    if (!mounted) return;
    setState(() {
      _listening = true;
      _speaking = null;
      _input.clear();
    });
    await _speech.listen(
      listenOptions: SpeechListenOptions(
        localeId: L.speechLocale,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        partialResults: true,
        listenMode: ListenMode.dictation,
      ),
      onResult: (r) {
        if (!mounted) return;
        setState(() => _input.text = r.recognizedWords);
        // Send as soon as the farmer stops talking.
        if (r.finalResult && r.recognizedWords.trim().isNotEmpty) {
          setState(() => _listening = false);
          _send(r.recognizedWords);
        }
      },
    );
  }

  Future<void> _listen(int index, String text) async {
    if (_speaking == index) {
      await _tts.stop();
      if (mounted) setState(() => _speaking = null);
      return;
    }
    await _tts.stop();
    await _tts.setLanguage(L.ttsLocale);
    await _tts.setSpeechRate(0.45);
    _tts.setCompletionHandler(() {
      if (mounted) setState(() => _speaking = null);
    });
    if (!mounted) return;
    setState(() => _speaking = index);
    await _tts.speak(text);
  }

  // Leaf problems are better answered by a photo check.
  static final _leafWords = RegExp(r'leaf|leaves|spot|disease|pest|पत्त|धब्ब|रोग|कीट', caseSensitive: false);

  Future<void> _send(String text) async {
    final question = text.trim();
    if (question.isEmpty || _busy) return;
    final history = [
      for (final m in _messages) {'role': m.fromFarmer ? 'farmer' : 'agrismart', 'text': m.text},
    ];
    setState(() {
      _messages.add(_Message(true, question));
      _busy = true;
      _input.clear();
    });
    _toBottom();
    try {
      final res = await Api.ask(question, fieldId: _fieldId, history: history);
      if (!mounted) return;
      setState(() {
        _messages.add(_Message(false, '${res['answer'] ?? ''}'));
        final next = (res['follow_ups'] as List?)?.cast<String>() ?? const [];
        if (next.isNotEmpty) _suggestions = next.take(3).toList();
      });
      // Me → "Read advice aloud" is on: speak the answer straight away.
      if (Settings.readAloud.value) _listen(_messages.length - 1, _messages.last.text);
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
      _toBottom();
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const PageTitle('askTitle')),
      body: Column(children: [
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            children: [
              if (_field != null) ...[
                Wrap(spacing: 6, runSpacing: 6, children: [
                  Pill.neutral(_field!.name),
                  if (_field!.crop != null)
                    Pill.neutral([cap(_field!.crop), if (_field!.season != null) cap(_field!.season)].join(' · ')),
                  if (_field!.soilType != null) Pill.neutral('${cap(_field!.soilType)} ${L.t('soil').toLowerCase()}'),
                  if (_hasSoilCard) Pill('${L.t('soilCard')} ✓'),
                ]),
                const SizedBox(height: 8),
              ],
              if (_messages.isEmpty)
                AppCard(
                  child: Row(children: [
                    const Icon(Icons.auto_awesome, color: AppColors.warn),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(L.t('askIntro'), style: const TextStyle(fontSize: 15, height: 1.4)),
                    ),
                  ]),
                ),
              for (var i = 0; i < _messages.length; i++) ...[
                _Bubble(message: _messages[i]),
                if (!_messages[i].fromFarmer)
                  Wrap(spacing: 4, children: [
                    TextButton.icon(
                      onPressed: () => _listen(i, _messages[i].text),
                      icon: Icon(_speaking == i ? Icons.stop_circle_outlined : Icons.volume_up_outlined, size: 20),
                      label: Text(_speaking == i ? L.t('stop') : L.t('listen')),
                    ),
                    if (i > 0 && _leafWords.hasMatch('${_messages[i - 1].text} ${_messages[i].text}'))
                      TextButton.icon(
                        onPressed: () => context.go('/scan'),
                        icon: const Icon(Icons.center_focus_weak, size: 20),
                        label: Text(L.t('scanLeaf')),
                      ),
                  ]),
              ],
              if (_busy)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(L.t('thinking'), style: const TextStyle(color: AppColors.muted)),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: _suggestions.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => ActionChip(
              label: Text(_suggestions[i]),
              onPressed: _busy ? null : () => _send(_suggestions[i]),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
            child: Column(children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _send,
                    decoration: InputDecoration(hintText: _listening ? L.t('listening') : L.t('askHint')),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 52,
                  height: 52,
                  child: IconButton.filled(
                    tooltip: L.t('speak'),
                    style: IconButton.styleFrom(
                      backgroundColor: _listening ? AppColors.bad : AppColors.soil,
                      foregroundColor: _listening ? Colors.white : AppColors.turmeric,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: _busy ? null : _toggleMic,
                    icon: Icon(_listening ? Icons.stop : Icons.mic_none),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 52,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(52, 52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: _busy ? null : () => _send(_input.text),
                    child: const Icon(Icons.send),
                  ),
                ),
              ]),
              const SizedBox(height: 6),
              Text(
                L.t('aiNote'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  final _Message message;
  const _Bubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final mine = message.fromFarmer;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
        decoration: BoxDecoration(
          color: mine ? AppColors.soil : Colors.white,
          border: mine ? null : Border.all(color: AppColors.line),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(mine ? 18 : 4),
            bottomRight: Radius.circular(mine ? 4 : 18),
          ),
        ),
        child: Text(
          message.text,
          style: TextStyle(
            fontSize: 15,
            height: 1.4,
            color: mine ? Colors.white : AppColors.ink,
          ),
        ),
      ),
    );
  }
}
