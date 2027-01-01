import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/ai_code_lookup.dart';
import '../../../../../core/services/ai_mechanic_service.dart';
import '../../../../../core/services/ai_voice.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

/// A conversation about the codes the app just read: the assistant
/// explains them for this car (from its VIN), says how urgent they are,
/// and answers the owner's follow-up questions.
///
/// It opens by asking for the explanation itself, so the owner sees an
/// answer without having to know what to ask.
/// Takes or picks a photo; null when the user backs out.
typedef AiPhotoPicker = Future<Uint8List?> Function(ImageSource source);

/// Resized on the phone: a dashboard symbol reads fine at this size, and
/// it keeps each photo to a few hundred KB.
Future<Uint8List?> _pickWithImagePicker(ImageSource source) async {
  final file = await ImagePicker().pickImage(
    source: source,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 80,
  );
  return file?.readAsBytes();
}

class AiMechanicScreen extends StatefulWidget {
  const AiMechanicScreen({
    super.key,
    required this.vehicle,
    required this.codes,
    this.scanned = true,
    this.purpose = AiPurpose.diagnosis,
    this.inspection,
    this.service,
    this.startWithPhoto = false,
    this.pickPhoto,
    this.recorder,
    this.speaker,
  });

  /// Route name, so the bubble knows when the chat is already open.
  static const routeName = '/ai-mechanic';

  final AiVehicle vehicle;
  final List<AiCode> codes;

  /// False when opened before any scan: there are no codes to explain, so
  /// the chat waits for a question instead of asking for an explanation.
  final bool scanned;

  /// [AiPurpose.prePurchase]: the user is deciding whether to buy the car,
  /// and [inspection] holds what the check found beyond the codes.
  final AiPurpose purpose;
  final AiInspection? inspection;

  bool get _buying => purpose == AiPurpose.prePurchase;

  /// Defaults to one talking to the app's backend.
  final AiMechanicService? service;

  /// Opens the camera / gallery choice straight away, for "what is this
  /// warning light?".
  final bool startWithPhoto;

  /// Defaults to the image picker (camera or gallery).
  final AiPhotoPicker? pickPhoto;

  /// Default to the phone's microphone and voices.
  final AiVoiceRecorder? recorder;
  final AiSpeaker? speaker;

  @override
  State<AiMechanicScreen> createState() => _AiMechanicScreenState();
}

/// Where a spoken question is on its way to being asked.
enum _Voice { idle, starting, listening, transcribing }

class _AiMechanicScreenState extends State<AiMechanicScreen>
    with WidgetsBindingObserver {
  late final AiMechanicService _service = widget.service ?? AiMechanicService();
  late final AiVoiceRecorder _recorder = widget.recorder ?? AiVoiceRecorder();
  late final AiSpeaker _speaker = widget.speaker ?? AiSpeaker();
  final _input = TextEditingController();
  final _scroll = ScrollController();

  /// Finished turns, in order: exactly what is sent back next time.
  final List<AiTurn> _history = [];

  /// The reply being written, while it streams.
  String? _streaming;
  StreamSubscription<String>? _reply;
  AiFailure? _failure;

  /// A photo waiting to go with the next question.
  AiPhoto? _attached;

  /// Looking up the codes a question names, before it is sent.
  bool _lookingUp = false;

  _Voice _voice = _Voice.idle;
  Duration _listened = Duration.zero;
  Timer? _clock;

  /// The turn being read aloud.
  int? _speaking;

  bool get _busy => _reply != null || _lookingUp;

  int get _photosSent => _history.where((t) => t.photo != null).length;

  bool get _canAttach =>
      !_busy &&
      !_full &&
      _attached == null &&
      _photosSent < AiMechanicService.maxPhotos;

  /// Room for one more question and its answer.
  bool get _full => _history.length + 2 > AiMechanicService.maxTurns;

  static const _suggestions = [
    'ai_suggest_drive',
    'ai_suggest_cost',
    'ai_suggest_diy',
    'ai_suggest_workshop',
  ];

  /// Follow-ups for someone deciding whether to buy.
  static const _buyerSuggestions = [
    'ai_suggest_pp_walk',
    'ai_suggest_pp_price',
    'ai_suggest_pp_seller',
    'ai_suggest_pp_workshop',
  ];

  /// Before any scan: everyday questions instead of follow-ups.
  static const _openers = [
    'ai_suggest_light',
    'ai_suggest_noise',
    'ai_suggest_service',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.startWithPhoto) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _attachPhoto();
      });
      return;
    }
    // Ask for the explanation straight away, in the owner's words.
    if (!widget.scanned) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ask(
        context.tr(
          widget._buying
              ? 'ai_kickoff_pp'
              : widget.codes.isEmpty
              ? 'ai_kickoff_no_codes'
              : 'ai_kickoff',
        ),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    unawaited(_recorder.cancel().whenComplete(_recorder.dispose));
    unawaited(_speaker.stop());
    _reply?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Never listens or talks on from the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused) return;
    if (_voice == _Voice.listening) _cancelListening();
    _stopSpeaking();
  }

  // ── Voice ─────────────────────────────────────────────────────────────

  Future<void> _listen() async {
    if (_busy || _full || _voice != _Voice.idle) return;
    _stopSpeaking();
    setState(() => _voice = _Voice.starting);
    var started = false;
    try {
      started = await _recorder.start();
    } catch (_) {
      // No microphone, or another app holds it.
    }
    if (!mounted) {
      // Closed while the permission question was up.
      if (started) unawaited(_recorder.cancel());
      return;
    }
    if (!started) {
      setState(() => _voice = _Voice.idle);
      _say(context.tr('ai_voice_no_mic'));
      return;
    }
    setState(() {
      _voice = _Voice.listening;
      _listened = Duration.zero;
    });
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _listened += const Duration(seconds: 1));
      if (_listened >= AiMechanicService.maxRecording) _finishListening();
    });
  }

  void _cancelListening() {
    _clock?.cancel();
    unawaited(_recorder.cancel());
    if (mounted) setState(() => _voice = _Voice.idle);
  }

  /// Ends the recording and asks what was said in it.
  Future<void> _finishListening() async {
    if (_voice != _Voice.listening) return;
    _clock?.cancel();
    setState(() => _voice = _Voice.transcribing);
    final codes = [for (final c in widget.codes) c.code];
    final language = Localizations.localeOf(context).languageCode;
    var heard = '';
    String? problem;
    try {
      final recording = await _recorder.stop();
      if (recording != null && recording.isNotEmpty) {
        heard = await _service.transcribe(
          recording,
          language: language,
          codes: codes,
        );
      }
      if (heard.isEmpty) problem = 'ai_voice_nothing_heard';
    } on AiMechanicException catch (e) {
      problem = switch (e.failure) {
        AiFailure.notConfigured => 'ai_voice_error_notConfigured',
        AiFailure.rateLimited ||
        AiFailure.offline ||
        AiFailure.signedOut => 'ai_error_${e.failure.name}',
        _ => 'ai_voice_error_failed',
      };
    } catch (_) {
      problem = 'ai_voice_error_failed';
    }
    if (!mounted) return;
    setState(() => _voice = _Voice.idle);
    if (problem != null) {
      _say(context.tr(problem));
    } else {
      _ask(AiCodeLookup.tidy(heard, codes), spoken: true);
    }
  }

  Future<void> _speak(int turn) async {
    _stopSpeaking();
    setState(() => _speaking = turn);
    var spoke = false;
    try {
      spoke = await _speaker.speak(_history[turn].text);
    } catch (_) {
      // No speech engine on this phone.
    }
    // Stopped, or another answer took over meanwhile.
    if (!mounted || _speaking != turn) return;
    setState(() => _speaking = null);
    if (!spoke) _say(context.tr('ai_voice_no_voice'));
  }

  void _stopSpeaking() {
    if (_speaking == null) return;
    unawaited(_speaker.stop());
    setState(() => _speaking = null);
  }

  // ── Conversation ──────────────────────────────────────────────────────

  void _ask(String text, {bool spoken = false}) {
    final photo = _attached;
    // A photo alone is a question too: "what is this?".
    final question = text.trim().isEmpty && photo != null
        ? context.tr('ai_photo_default')
        : text.trim();
    if (question.isEmpty || _busy || _full) return;
    _stopSpeaking();
    _input.clear();
    final asked = question.length > AiMechanicService.maxMessageLength
        ? question.substring(0, AiMechanicService.maxMessageLength)
        : question;
    setState(() {
      _history.add(AiTurn.user(asked, photo: photo, spoken: spoken));
      _attached = null;
      _failure = null;
    });
    // Codes the report already describes need no looking up.
    final onCar = {for (final c in widget.codes) c.code.toUpperCase()};
    final others = [
      for (final c in AiCodeLookup.codesIn(asked))
        if (!onCar.contains(c)) c,
    ];
    if (others.isEmpty) {
      _send();
    } else {
      _lookUpThenSend(others);
    }
  }

  /// Adds what the app's database says about [codes] to the question just
  /// asked, so the answer agrees with the rest of the app.
  Future<void> _lookUpThenSend(List<String> codes) async {
    setState(() {
      _lookingUp = true;
      _streaming = '';
    });
    var info = const <AiCodeInfo>[];
    try {
      info = await AiCodeLookup.describe(
        codes,
        language: Localizations.localeOf(context).languageCode,
        maker: OBDService.instance.profileFor(widget.vehicle.vin)?.id,
      );
    } catch (_) {
      // The question still goes, without it.
    }
    if (!mounted) return;
    final turn = _history.removeLast();
    _history.add(
      AiTurn.user(
        turn.text,
        photo: turn.photo,
        spoken: turn.spoken,
        codeInfo: info,
      ),
    );
    _lookingUp = false;
    _send();
  }

  /// Camera or gallery, then the photo waits in the composer for an
  /// optional question.
  Future<void> _attachPhoto() async {
    if (!_canAttach) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: KitColors.card,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(
                Icons.photo_camera_outlined,
                color: AppColors.accentCyan,
              ),
              title: Text(sheet.tr('ai_photo_camera')),
              onTap: () => Navigator.pop(sheet, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(
                Icons.photo_library_outlined,
                color: AppColors.accentCyan,
              ),
              title: Text(sheet.tr('ai_photo_gallery')),
              onTap: () => Navigator.pop(sheet, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    Uint8List? bytes;
    try {
      bytes = await (widget.pickPhoto ?? _pickWithImagePicker)(source);
    } catch (_) {
      // No permission, or no camera.
      if (mounted) _say(context.tr('ai_photo_failed'));
      return;
    }
    if (bytes == null || !mounted) return;
    final photo = AiPhoto.of(bytes);
    if (photo == null) {
      _say(context.tr('ai_photo_unsupported'));
      return;
    }
    setState(() => _attached = photo);
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          // Above the composer: the next thing tapped is the microphone.
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16.w, 0, 16.w, 76.h),
        ),
      );
  }

  /// Asks for the reply to the last user turn.
  void _send() {
    setState(() => _streaming = '');
    _scrollToEnd();
    final language = Localizations.localeOf(context).languageCode;
    _reply = _service
        .reply(
          vehicle: widget.vehicle,
          codes: widget.codes,
          scanned: widget.scanned,
          purpose: widget.purpose,
          inspection: widget.inspection,
          history: List.unmodifiable(_history),
          language: language,
        )
        .listen(
          (piece) {
            setState(() => _streaming = (_streaming ?? '') + piece);
            _scrollToEnd();
          },
          onError: (Object e) {
            setState(() {
              // A half answer is not kept in the history: the retry asks
              // the same question again from the same place.
              _streaming = null;
              _reply = null;
              _failure = e is AiMechanicException
                  ? e.failure
                  : AiFailure.unavailable;
            });
            _scrollToEnd();
          },
          onDone: () {
            if (!mounted || _reply == null) return;
            final text = (_streaming ?? '').trim();
            setState(() {
              if (text.isNotEmpty) _history.add(AiTurn.assistant(text));
              _streaming = null;
              _reply = null;
              if (text.isEmpty) _failure = AiFailure.unavailable;
            });
            // Asked aloud, answered aloud.
            final turns = _history.length;
            if (text.isNotEmpty && _history[turns - 2].spoken) {
              _speak(turns - 1);
            }
          },
          cancelOnError: true,
        );
  }

  void _retry() {
    if (_busy || _history.isEmpty || !_history.last.fromUser) return;
    setState(() => _failure = null);
    _send();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        navy: true,
        child: SafeArea(
          child: Column(
            children: [
              _header(),
              if (widget.codes.isNotEmpty) _codeStrip(),
              Expanded(child: _conversation()),
              _composer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final car = widget.vehicle.label;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(4.w, 8.h, 16.w, 4.h),
      child: Row(
        children: [
          IconButton(
            tooltip: context.tr('back'),
            icon: const Icon(Icons.arrow_back, color: AppColors.accentCyan),
            onPressed: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: KitHeader(
              context.tr(widget._buying ? 'ai_title_pp' : 'ai_title'),
              subtitle: car ?? context.tr('ai_car_unknown'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _codeStrip() {
    return SizedBox(
      height: 36.h,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: 16.w),
        scrollDirection: Axis.horizontal,
        itemCount: widget.codes.length,
        separatorBuilder: (_, _) => SizedBox(width: 6.w),
        itemBuilder: (context, i) {
          final c = widget.codes[i];
          return Center(
            child: KitChip(
              c.pending ? '${c.code} · ${context.tr('ai_pending')}' : c.code,
              tone: c.pending ? KitTone.warn : KitTone.orange,
              textDirection: TextDirection.ltr,
            ),
          );
        },
      ),
    );
  }

  Widget _conversation() {
    final showSuggestions =
        !_busy &&
        _failure == null &&
        _history.length >= 2 &&
        !_history.last.fromUser &&
        !_full;
    return ListView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 12.h),
      children: [
        _notice(),
        SizedBox(height: 12.h),
        if (!widget.scanned && _history.isEmpty) ...[
          _intro(),
          _chips(_openers),
        ],
        for (final (i, turn) in _history.indexed)
          _Bubble(
            turn.text,
            fromUser: turn.fromUser,
            photo: turn.photo,
            speaking: _speaking == i,
            onListen: turn.fromUser || _voice != _Voice.idle
                ? null
                : () => _speaking == i ? _stopSpeaking() : _speak(i),
          ),
        if (_streaming != null)
          _streaming!.isEmpty
              ? const _Typing()
              : _Bubble(_streaming!, fromUser: false),
        if (_failure != null) _failureCard(_failure!),
        if (showSuggestions)
          _chips(widget._buying ? _buyerSuggestions : _suggestions),
        if (_full) ...[
          SizedBox(height: 8.h),
          Text(
            context.tr('ai_chat_full'),
            textAlign: TextAlign.center,
            style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
          ),
        ],
      ],
    );
  }

  Widget _notice() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline_rounded,
          size: 14.r,
          color: AppColors.textSecondary,
        ),
        SizedBox(width: 6.w),
        Expanded(
          child: Text(
            context.tr('ai_disclaimer'),
            style: AppTextStyles.caption.copyWith(fontSize: 11.sp),
          ),
        ),
      ],
    );
  }

  Widget _failureCard(AiFailure failure) {
    final canRetry =
        failure != AiFailure.notConfigured &&
        failure != AiFailure.signedOut &&
        _history.isNotEmpty &&
        _history.last.fromUser;
    return Padding(
      padding: EdgeInsets.only(top: 4.h, bottom: 8.h),
      child: KitCard(
        accent: AppColors.statusWarning,
        padding: EdgeInsets.all(12.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                context.tr('ai_error_${failure.name}'),
                style: AppTextStyles.body.copyWith(fontSize: 13.sp),
              ),
            ),
            if (canRetry) ...[
              SizedBox(height: 10.h),
              KitButton(
                label: context.tr('retry'),
                icon: Icons.refresh_rounded,
                variant: KitButtonVariant.raised,
                compact: true,
                onPressed: _retry,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// What the assistant can do before a scan, with a way to run one.
  Widget _intro() {
    return Padding(
      padding: EdgeInsets.only(bottom: 10.h),
      child: KitCard(
        padding: EdgeInsets.all(14.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tr('ai_intro'),
              style: AppTextStyles.body.copyWith(fontSize: 14.sp, height: 1.5),
            ),
            SizedBox(height: 12.h),
            KitButton(
              label: context.tr('ai_photo_light'),
              icon: Icons.photo_camera_outlined,
              compact: true,
              onPressed: _canAttach ? _attachPhoto : null,
            ),
            SizedBox(height: 8.h),
            KitButton(
              label: context.tr('ai_scan_now'),
              icon: Icons.search_rounded,
              variant: KitButtonVariant.raised,
              compact: true,
              onPressed: () => Navigator.of(
                context,
              ).pushReplacementNamed(AppRoutes.diagnosticCodes),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chips(List<String> keys) {
    return Padding(
      padding: EdgeInsets.only(top: 4.h),
      child: Wrap(
        spacing: 8.w,
        runSpacing: 8.h,
        children: [
          for (final key in keys)
            ActionChip(
              label: Text(context.tr(key)),
              labelStyle: AppTextStyles.label.copyWith(
                fontSize: 12.sp,
                color: AppColors.accentCyan,
              ),
              backgroundColor: KitColors.card,
              side: BorderSide(
                color: AppColors.accentCyan.withValues(alpha: 0.35),
              ),
              onPressed: () => _ask(context.tr(key)),
            ),
        ],
      ),
    );
  }

  Widget _composer() {
    final enabled = !_busy && !_full;
    final attached = _attached;
    return Container(
      padding: EdgeInsets.fromLTRB(8.w, 8.h, 12.w, 8.h),
      decoration: const BoxDecoration(
        color: KitColors.card,
        border: Border(top: BorderSide(color: KitColors.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (attached != null) _attachedPreview(attached),
          if (_voice == _Voice.idle || _voice == _Voice.starting)
            _composerRow(enabled)
          else
            _voiceRow(),
        ],
      ),
    );
  }

  /// The photo waiting to be sent, with a way to drop it.
  Widget _attachedPreview(AiPhoto photo) {
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 4.w, bottom: 8.h),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10.r),
            child: Image.memory(
              photo.bytes,
              key: const ValueKey('ai-attached-photo'),
              width: 56.r,
              height: 56.r,
              fit: BoxFit.cover,
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              context.tr('ai_photo_ready'),
              style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
            ),
          ),
          IconButton(
            tooltip: context.tr('ai_photo_remove'),
            icon: const Icon(
              Icons.close_rounded,
              color: AppColors.textSecondary,
            ),
            onPressed: () => setState(() => _attached = null),
          ),
        ],
      ),
    );
  }

  /// Shown instead of the text field while listening and transcribing.
  Widget _voiceRow() {
    final listening = _voice == _Voice.listening;
    final time =
        '${_listened.inMinutes}:'
        '${(_listened.inSeconds % 60).toString().padLeft(2, '0')}';
    return Row(
      children: [
        IconButton(
          tooltip: context.tr('ai_voice_cancel'),
          onPressed: listening ? _cancelListening : null,
          icon: const Icon(Icons.close_rounded),
          color: AppColors.textSecondary,
          disabledColor: Colors.transparent,
        ),
        if (listening)
          const Icon(
            Icons.fiber_manual_record_rounded,
            color: AppColors.statusCritical,
            size: 14,
          ),
        SizedBox(width: 8.w),
        Expanded(
          child: Text(
            listening
                ? context.tr('ai_voice_listening').replaceAll('{t}', time)
                : context.tr('ai_voice_transcribing'),
            style: AppTextStyles.body.copyWith(fontSize: 14.sp),
          ),
        ),
        SizedBox(width: 8.w),
        _mainButton(
          tooltip: context.tr('ai_voice_send'),
          onPressed: listening ? _finishListening : null,
          icon: Icons.send_rounded,
          working: !listening,
        ),
      ],
    );
  }

  Widget _mainButton({
    required String tooltip,
    required VoidCallback? onPressed,
    required IconData icon,
    bool working = false,
  }) {
    return IconButton.filled(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: AppColors.accentCyan,
        foregroundColor: AppColors.onAccent,
        disabledBackgroundColor: KitColors.raised,
      ),
      icon: working
          ? SizedBox.square(
              dimension: 18.r,
              child: const CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accentCyan,
              ),
            )
          : Icon(icon),
    );
  }

  Widget _composerRow(bool enabled) {
    return Row(
      children: [
        IconButton(
          tooltip: context.tr('ai_photo_attach'),
          onPressed: _canAttach ? _attachPhoto : null,
          icon: const Icon(Icons.add_a_photo_outlined),
          color: AppColors.accentCyan,
          disabledColor: AppColors.textMuted,
        ),
        Expanded(
          child: TextField(
            controller: _input,
            enabled: enabled,
            minLines: 1,
            maxLines: 4,
            maxLength: AiMechanicService.maxMessageLength,
            buildCounter:
                (_, {required currentLength, required isFocused, maxLength}) =>
                    null,
            textInputAction: TextInputAction.send,
            onSubmitted: _ask,
            style: AppTextStyles.body.copyWith(fontSize: 14.sp),
            decoration: InputDecoration(
              hintText: context.tr('ai_input_hint'),
              hintStyle: AppTextStyles.caption,
              // The main button sends the photo, so the microphone moves
              // here: a photo can be asked about aloud too.
              suffixIcon: _attached == null
                  ? null
                  : IconButton(
                      tooltip: context.tr('ai_voice_ask'),
                      onPressed: enabled ? _listen : null,
                      icon: const Icon(Icons.mic_rounded),
                      color: AppColors.accentCyan,
                    ),
              filled: true,
              fillColor: KitColors.raised,
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 14.w,
                vertical: 10.h,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18.r),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        SizedBox(width: 8.w),
        // Nothing to send yet: the main button listens instead.
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _input,
          builder: (context, input, _) =>
              input.text.trim().isEmpty && _attached == null && !_busy
              ? _mainButton(
                  tooltip: context.tr('ai_voice_ask'),
                  onPressed: enabled ? _listen : null,
                  icon: Icons.mic_rounded,
                )
              : _mainButton(
                  tooltip: context.tr('ai_send'),
                  onPressed: enabled ? () => _ask(_input.text) : null,
                  icon: Icons.send_rounded,
                  working: _busy,
                ),
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(
    this.text, {
    required this.fromUser,
    this.photo,
    this.speaking = false,
    this.onListen,
  });

  final String text;
  final bool fromUser;
  final AiPhoto? photo;

  /// Being read aloud now; [onListen] starts and stops that. Null hides
  /// the button.
  final bool speaking;
  final VoidCallback? onListen;

  @override
  Widget build(BuildContext context) {
    final radius = Radius.circular(16.r);
    return Align(
      alignment: fromUser
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        margin: EdgeInsets.only(bottom: 8.h),
        constraints: BoxConstraints(maxWidth: 0.82.sw),
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
        decoration: BoxDecoration(
          color: fromUser
              ? AppColors.accentCyan.withValues(alpha: 0.16)
              : KitColors.card,
          border: Border.all(
            color: fromUser
                ? AppColors.accentCyan.withValues(alpha: 0.35)
                : KitColors.line,
          ),
          borderRadius: BorderRadiusDirectional.only(
            topStart: radius,
            topEnd: radius,
            bottomStart: fromUser ? radius : Radius.circular(4.r),
            bottomEnd: fromUser ? Radius.circular(4.r) : radius,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (photo != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10.r),
                child: Image.memory(
                  photo!.bytes,
                  height: 180.h,
                  fit: BoxFit.cover,
                  semanticLabel: context.tr('ai_photo_label'),
                ),
              ),
              SizedBox(height: 8.h),
            ],
            SelectableText(
              text,
              style: AppTextStyles.body.copyWith(fontSize: 14.sp, height: 1.5),
            ),
            if (onListen != null)
              TextButton.icon(
                onPressed: onListen,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.accentCyan,
                  padding: EdgeInsets.zero,
                  alignment: AlignmentDirectional.centerStart,
                ),
                icon: Icon(
                  speaking ? Icons.stop_rounded : Icons.volume_up_rounded,
                  size: 18.r,
                ),
                label: Text(
                  context.tr(speaking ? 'ai_voice_stop' : 'ai_voice_listen'),
                  style: AppTextStyles.label.copyWith(
                    fontSize: 12.sp,
                    color: AppColors.accentCyan,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "Thinking…" while the first words of a reply are on their way.
class _Typing extends StatelessWidget {
  const _Typing();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        margin: EdgeInsets.only(bottom: 8.h),
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
        decoration: BoxDecoration(
          color: KitColors.card,
          border: Border.all(color: KitColors.line),
          borderRadius: BorderRadius.circular(16.r),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 14.r,
              child: const CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accentCyan,
              ),
            ),
            SizedBox(width: 8.w),
            Semantics(
              liveRegion: true,
              child: Text(
                context.tr('ai_thinking'),
                style: AppTextStyles.caption.copyWith(fontSize: 13.sp),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
