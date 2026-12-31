import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_logger.dart';
import 'package:kitko/api/error_message.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/api/log_models.dart';
import 'package:kitko/api/user_profile.dart';
import 'package:kitko/format/date.dart';
import 'package:kitko/log/log_date.dart';
import 'package:kitko/log/log_draft_store.dart';
import 'package:kitko/log/log_edit_target.dart';
import 'package:kitko/log/log_editor.dart';
import 'package:kitko/log/log_photo_grid.dart';
import 'package:kitko/log/log_photo_picker.dart';
import 'package:kitko/log/log_problem.dart';
import 'package:kitko/log/log_trackables.dart';
import 'package:kitko/log/log_type.dart';
import 'package:kitko/log/log_type_grid.dart';
import 'package:kitko/log/my_logs_fetch.dart';
import 'package:kitko/map/cache_pin.dart';
import 'package:kitko/theme/motion.dart';
import 'package:kitko/widgets/error_card.dart';
import 'package:http/http.dart' as http;
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// The day a picked date becomes: today keeps the current time, a past day is
/// noon local so a timezone shift cannot move the log to the wrong day.
DateTime logDateFor(DateTime picked, DateTime now) => _sameDay(picked, now)
    ? now
    : DateTime(picked.year, picked.month, picked.day, 12);

/// The site's log form: type, date, rich text and the action bar that posts it.
class LogCacheScreen extends StatefulWidget {
  const LogCacheScreen({
    super.key,
    required this.cache,
    required this.logger,
    this.picker,
    this.draftStore,
    this.editing,
    this.details,
    this.siteDateFormat,
    this.onSessionExpired,
    this.openUrl,
  });

  final Cache cache;
  final CacheLogger logger;
  final LogPhotoPicker? picker;
  final LogDraftStore? draftStore;

  /// The log this form rewrites, or null when it creates a new one.
  final LogEditTarget? editing;

  /// The page the edit started from, needed to re-read my logs after a
  /// timeout to see whether the edit landed.
  final CacheDetails? details;

  /// The account's site date format, when the caller already knows it.
  final String? siteDateFormat;
  final VoidCallback? onSessionExpired;
  final Future<bool> Function(Uri url)? openUrl;

  /// The earliest day the picker allows, so a find can be backdated.
  static DateTime get firstSelectableDate => DateTime(2000);

  @override
  State<LogCacheScreen> createState() => _LogCacheScreenState();
}

class _LogCacheScreenState extends State<LogCacheScreen>
    with WidgetsBindingObserver {
  /// The widest the form's content gets; a landscape phone or tablet centres it.
  static const _formMaxWidth = 560.0;

  static const _spinner = SizedBox(
    width: 18,
    height: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );

  LogFormInfo? _info;
  bool _loading = true;
  bool _offlineDraft = false;
  String? _infoError;
  int? _typeId;
  int? _defaultTypeId;

  /// The problem reason picked from the sheet, or null when none was.
  String? _problem;
  bool _picking = false;
  DateTime _date = DateTime.now();
  late final QuillController _editor;
  final _editorKey = GlobalKey<LogEditorState>();

  final _photos = <_DraftPhoto>[];
  final _actions = <String, TrackableActionKind>{};
  List<InventoryTrackable> _trackables = const [];
  bool _loadingTrackables = false;
  String? _trackablesError;
  UserProfile? _profile;
  int? _favoritePoints;
  bool _favorite = false;

  bool _posting = false;
  bool _finishing = false;
  bool _closing = false;
  bool _confirming = false;
  String? _textError;
  String? _error;
  bool _unknown = false;
  bool _sessionExpired = false;

  String? _postedReference;
  int? _postedTypeId;
  _DraftPhoto? _uploading;
  int _failedPhotos = 0;
  int _failedCaptions = 0;
  int _failedDeletes = 0;
  int _uncertainPhotos = 0;
  final _deletedPhotoGuids = <String>{};

  late final LogDraftStore _draftStore;
  Timer? _draftTimer;
  String? _siteDateFormat;
  String? _initialDelta;
  String? _accountKey;

  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    _editor = logQuillController();
    _siteDateFormat = widget.siteDateFormat;
    final editing = widget.editing;
    if (editing != null) {
      _editor.document = Document.fromJson(logDeltaJsonFromHtml(editing.html));
      _date = editing.date;
      _favorite = editing.favorite;
      _initialDelta = jsonEncode(_editor.document.toDelta().toJson());
      for (final photo in editing.photos) {
        _photos.add(
          _DraftPhoto.existing(
            guid: photo.guid,
            url: photo.url,
            name: photo.name,
            description: photo.description,
          ),
        );
      }
    }
    _draftStore = widget.draftStore ?? SharedPreferencesLogDraftStore();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadForm());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    _editor.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_saveDraftNow());
    }
  }

  List<LogType> get _types {
    final info = _info;
    return info == null ? const [] : _selectableTypes(info);
  }

  List<LogType> _selectableTypes(LogFormInfo info) {
    final editing = widget.editing;
    return LogType.selectable([
      ...info.logTypes,
      if (editing != null && !info.logTypes.contains(editing.typeId))
        editing.typeId,
    ]);
  }

  bool get _photosChanged {
    final original = widget.editing?.photos ?? const <LogEditPhoto>[];
    if (_photos.length != original.length) return true;
    for (var index = 0; index < _photos.length; index++) {
      final current = _photos[index];
      final old = original[index];
      if (current.guid != old.guid ||
          current.name != old.name ||
          current.description != old.description) {
        return true;
      }
    }
    return false;
  }

  bool get _dirty {
    final trackable = _actions.values.any(
      (kind) => kind != TrackableActionKind.none,
    );
    if (_isEdit) {
      final editing = widget.editing!;
      final textChanged =
          jsonEncode(_editor.document.toDelta().toJson()) != _initialDelta;
      final typeChanged = _defaultTypeId != null && _typeId != editing.typeId;
      final dateChanged = !_sameDay(_date, editing.date);
      return textChanged ||
          _photosChanged ||
          typeChanged ||
          dateChanged ||
          _favorite != editing.favorite ||
          trackable;
    }
    final text = _editor.document.toPlainText().trim().isNotEmpty;
    final typeChanged = _defaultTypeId != null && _typeId != _defaultTypeId;
    final dateChanged = !_isToday(_date);
    return _offlineDraft ||
        text ||
        _photosChanged ||
        typeChanged ||
        dateChanged ||
        _favorite ||
        trackable;
  }

  static bool _isToday(DateTime date) => _sameDay(date, DateTime.now());

  bool get _locked => _posting || _postedReference != null || _finishing;

  bool get _photoRetryable =>
      _failedPhotos > 0 || _failedCaptions > 0 || _failedDeletes > 0;

  bool get _photoFailure => _photoRetryable || _uncertainPhotos > 0;

  bool get _isFindType => LogType.all[_typeId]?.isFind ?? false;

  bool get _canFavorite =>
      _isFindType &&
      (widget.editing?.favorite == true ||
          (_profile?.isPremium == true && (_favoritePoints ?? 0) > 0));

  String get _favoriteSubtitle {
    if (_isEdit) return 'This log used a favourite point';
    return _favoritePoints == 1
        ? 'Uses your only favourite point'
        : 'Uses one of your $_favoritePoints favourite points';
  }

  String get _buttonLabel => _isEdit
      ? 'Save changes'
      : switch (_typeId) {
          2 => 'Post find',
          3 => 'Post DNF',
          4 => 'Post note',
          _ => 'Post log',
        };

  String get _postingLabel {
    final done = _photos.where((photo) => photo.uploaded).length;
    return _uploading == null
        ? 'Posting…'
        : 'Posting photos ${done + 1} of ${_photos.length}…';
  }

  /// The guids of the original photos still on the form, sent with the edit.
  List<String> get _keptPhotoGuids => [
    for (final photo in _photos)
      if (photo.guid != null) photo.guid!,
  ];

  String get _dateLabel {
    final date = formatDate(_date);
    return _isToday(_date) ? 'Today · $date' : date;
  }

  Future<void> _resolveDraftAccount(UserProfile? profile) async {
    if (profile == null) {
      try {
        _accountKey = await readDraftAccount();
      } on Object {
        // Without a stored account only legacy drafts are readable.
      }
      return;
    }
    final account = profile.referenceCode ?? profile.username;
    _accountKey = account;
    try {
      final stored = await readDraftAccount();
      if (stored != null && stored != account) {
        await _draftStore.clearAll();
      }
      await writeDraftAccount(account);
    } on Object {
      // A failed account sync must not block the form.
    }
  }

  Future<void> _loadForm() async {
    final wasOfflineDraft = _offlineDraft;
    setState(() {
      _loading = true;
      _infoError = null;
      _sessionExpired = false;
    });
    final profileFuture = widget.logger.profile().then<UserProfile?>(
      (profile) => profile,
      onError: (Object _) => null,
    );
    final formFuture = widget.logger.loadLogForm(
      widget.cache.geocode,
      logCode: widget.editing?.code,
    );
    formFuture.ignore();
    final profile = await profileFuture;
    if (!_isEdit) {
      await _resolveDraftAccount(profile);
    }
    SavedLogDraft? draft;
    if (!_isEdit && !wasOfflineDraft) {
      try {
        draft = await _draftStore.read(
          widget.cache.geocode,
          account: _accountKey,
        );
      } on Object {
        // A failed draft read leaves the form without a saved draft.
      }
    }
    if (!mounted) return;
    try {
      final info = await formFuture;
      if (!mounted) return;
      if (wasOfflineDraft) {
        _applyInfoKeepingCurrent(info);
      } else {
        _applyForm(info, draft);
      }
      unawaited(_loadExtras(profile));
      if (info.trackables.isEmpty ||
          info.totalTrackables > info.trackables.length) {
        unawaited(_loadAllTrackables());
      }
    } on SessionExpiredException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _sessionExpired = true;
      });
    } on Object catch (error) {
      if (!mounted) return;
      if (wasOfflineDraft) {
        setState(() {
          _loading = false;
          _offlineDraft = true;
        });
        return;
      }
      final saved = draft;
      if (_isEdit || saved == null) {
        setState(() {
          _loading = false;
          _infoError = requestErrorMessage(error);
        });
        return;
      }
      final savedType = saved.typeId;
      final typeId =
          savedType != null && LogType.selectable([savedType]).isNotEmpty
          ? savedType
          : 4;
      _applyForm(LogFormInfo(logTypes: [typeId]), saved, offline: true);
    }
  }

  void _applyInfoKeepingCurrent(LogFormInfo info) {
    final types = _selectableTypes(info);
    final defaultType = _defaultTypeOf(types);
    final typeId = _typeId;
    final offersType =
        typeId != null &&
        (types.any((type) => type.id == typeId) ||
            typeId == 7 && types.any((type) => type.id == 45));
    setState(() {
      _info = info;
      _loading = false;
      _offlineDraft = false;
      _trackables = info.trackables;
      _defaultTypeId = defaultType;
      if (!offersType) {
        _typeId = defaultType;
        _problem = null;
      }
    });
  }

  void _applyForm(
    LogFormInfo info,
    SavedLogDraft? draft, {
    bool offline = false,
  }) {
    final types = _selectableTypes(info);
    setState(() {
      _info = info;
      _loading = false;
      _offlineDraft = offline;
      _trackables = info.trackables;
      _actions.clear();
      _typeId = widget.editing?.typeId ?? _defaultTypeOf(types);
      _defaultTypeId = _typeId;
      if (draft != null) _applyDraft(draft, types);
    });
  }

  static int? _defaultTypeOf(List<LogType> types) {
    if (types.isEmpty) return null;
    return types.any((type) => type.id == 2) ? 2 : types.first.id;
  }

  void _selectType(int tapped) {
    if (_locked) return;
    // The grid folds type 7 behind the 45 tile, so a tap keeps the picked type.
    final id =
        tapped == 45 &&
            (_typeId == 7 || LogProblem.byCode(_problem)?.typeId == 7)
        ? 7
        : tapped;
    final leavingProblems = id != 45 && id != 7;
    setState(() {
      _typeId = id;
      _textError = null;
      if (LogType.of(id)?.isFind != true) _favorite = false;
      if (leavingProblems) {
        _problem = null;
        if (isProblemSentence(_editor.document.toPlainText())) {
          _setEditorText('');
        }
      }
    });
    _saveDraftSoon();
    if (tapped == 45 && !_isEdit) unawaited(_openProblems());
  }

  Future<void> _openProblems() async {
    final code = await LogProblemSheet.show(context, selected: _problem);
    if (code == null || !mounted) return;
    final problem = LogProblem.byCode(code);
    if (problem == null) return;
    await _applyProblem(problem);
  }

  /// Applies a picked reason: the type it posts, its sentence, and the row.
  Future<void> _applyProblem(LogProblem problem) async {
    if (_locked || _picking) return;
    if (problem.code == _problem) return;
    final text = _editor.document.toPlainText().trim();
    final writes = problem.sentence.isNotEmpty;
    if (writes && text.isNotEmpty && !isProblemSentence(text)) {
      _picking = true;
      final replace = await _confirmReplace();
      _picking = false;
      if (replace != true || !mounted) return;
    }
    setState(() {
      _problem = problem.code;
      _typeId = problem.typeId;
      _textError = null;
      if (writes) {
        _setEditorText(problem.sentence);
      } else if (isProblemSentence(text)) {
        _setEditorText('');
      }
    });
    _saveDraftSoon();
  }

  Future<bool?> _confirmReplace() => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('This reason will replace your text. Continue?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Continue'),
        ),
      ],
    ),
  );

  /// The one place the editor's whole document is rewritten.
  void _setEditorText(String text) {
    final insert = text.isEmpty ? '\n' : '$text\n';
    _editor.document = Document.fromJson([
      {'insert': insert},
    ]);
    _editor.updateSelection(
      TextSelection.collapsed(offset: insert.length - 1),
      ChangeSource.local,
    );
  }

  Future<void> _loadExtras(UserProfile? profile) async {
    if (profile == null) return;
    final dateFormat = profile.dateFormat;
    if (!mounted) return;
    setState(() {
      _siteDateFormat ??= dateFormat;
      _profile = profile;
    });
    final reference = profile.referenceCode;
    if (reference == null) return;
    try {
      final points = await widget.logger.loadFavoritePoints(reference);
      if (!mounted) return;
      setState(() => _favoritePoints = points);
    } on Object {
      // The favourite is optional; a failed points read leaves it out.
    }
  }

  Future<void> _loadAllTrackables() async {
    setState(() {
      _loadingTrackables = true;
      _trackablesError = null;
    });
    try {
      final all = await widget.logger.loadTrackableInventory();
      if (!mounted) return;
      setState(() {
        _trackables = all;
        _loadingTrackables = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loadingTrackables = false;
        _trackablesError = 'Could not load your trackables';
      });
    }
  }

  void _setTrackable(String referenceCode, TrackableActionKind kind) {
    if (_locked) return;
    setState(() => _actions[referenceCode] = kind);
    _saveDraftSoon();
  }

  void _applyDraft(SavedLogDraft saved, List<LogType> types) {
    final typeRestored =
        saved.typeId != null &&
        (types.any((type) => type.id == saved.typeId) ||
            saved.typeId == 7 && types.any((type) => type.id == 45));
    if (typeRestored) _typeId = saved.typeId;
    _date = saved.date;
    _favorite = saved.favorite;
    _problem = typeRestored && (saved.typeId == 45 || saved.typeId == 7)
        ? LogProblem.byCode(saved.problem)?.code
        : null;
    _actions
      ..clear()
      ..addAll(saved.trackables);
    _editor.document = Document.fromJson(
      logDeltaJsonFromMarkdown(saved.markdown),
    );
  }

  void _saveDraftSoon() {
    if (_isEdit || _postedReference != null) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_saveDraftNow()),
    );
  }

  Future<void> _saveDraftNow() async {
    final typeId = _typeId;
    if (_isEdit || typeId == null || _postedReference != null || _finishing) {
      return;
    }
    await _draftStore.write(
      widget.cache.geocode,
      SavedLogDraft(
        typeId: typeId,
        date: _date,
        markdown: logMarkdownFrom(_editor),
        favorite: _favorite,
        trackables: Map.of(_actions),
        problem: _problem,
      ),
      account: _accountKey,
    );
  }

  Future<void> _finish(int typeId) async {
    if (_finishing) return;
    _draftTimer?.cancel();
    unawaited(_clearDraft());
    AppMotion.successHaptic();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final backgrounded =
        lifecycle == AppLifecycleState.paused ||
        lifecycle == AppLifecycleState.inactive ||
        lifecycle == AppLifecycleState.hidden;
    if (AppMotion.reduced(context) || backgrounded) {
      Navigator.of(context).pop(typeId);
      return;
    }
    setState(() => _finishing = true);
    await Future<void>.delayed(AppMotion.emphasized);
    if (mounted) Navigator.of(context).pop(typeId);
  }

  void _discard() {
    _draftTimer?.cancel();
    unawaited(_clearDraft());
    Navigator.of(context).pop(_postedReference == null ? null : _postedTypeId);
  }

  Future<void> _clearDraft() async {
    if (_isEdit) return;
    try {
      await _draftStore.clear(widget.cache.geocode, account: _accountKey);
    } on Object {
      // A failed clear must not block leaving the form.
    }
  }

  void _onChanged() {
    if (_locked) return;
    if (_textError != null) setState(() => _textError = null);
    _saveDraftSoon();
  }

  Future<void> _addPhoto() async {
    if (_locked || _photos.length >= 10) return;
    final source = await showModalBottomSheet<LogPhotoSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.of(context).pop(LogPhotoSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.of(context).pop(LogPhotoSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final picker = widget.picker ?? const DeviceLogPhotoPicker();
    final Uint8List? bytes;
    try {
      bytes = await picker.pick(source);
    } on Object {
      if (!mounted) return;
      setState(() => _error = 'That photo could not be read.');
      return;
    }
    final picked = bytes;
    if (picked == null || !mounted) return;
    setState(() {
      _error = null;
      _photos.add(_DraftPhoto(picked));
    });
    _saveDraftSoon();
  }

  Future<void> _editPhoto(int index) async {
    if (_locked) return;
    final photo = _photos[index];
    final details = await showDialog<({String name, String description})>(
      context: context,
      builder: (context) =>
          _PhotoDetailsDialog(name: photo.name, description: photo.description),
    );
    if (details == null || !mounted) return;
    setState(() {
      photo.name = details.name;
      photo.description = details.description;
    });
  }

  void _removePhoto(int index) {
    if (_locked) return;
    setState(() => _photos.removeAt(index));
    _saveDraftSoon();
  }

  /// The title c:geo gives a photo: its name, or its default numbered title.
  String _photoTitle(int index) {
    final name = _photos[index].name;
    if (name.trim().isNotEmpty) return name;
    return _photos.length <= 1 ? 'Image' : 'Image ${index + 1}';
  }

  /// Uploads new photos, saves changed captions, then deletes removed photos,
  /// in the same order c:geo uses after a log create or edit.
  Future<void> _syncPhotos(int typeId) async {
    var failed = 0;
    var captions = 0;
    var deletes = 0;
    var uncertain = 0;
    for (final (index, photo) in _photos.indexed) {
      if (!photo.uploaded) {
        if (photo.uncertain) {
          uncertain++;
          continue;
        }
        setState(() => _uploading = photo);
        try {
          photo.guid = await widget.logger.uploadLogPhoto(
            _postedReference!,
            photo.bytes!,
          );
          photo.uploaded = true;
        } on SessionExpiredException {
          _sessionExpiredDuringUpload();
          return;
        } on TimeoutException {
          photo.uncertain = true;
          uncertain++;
          continue;
        } on http.ClientException {
          photo.uncertain = true;
          uncertain++;
          continue;
        } on Object {
          failed++;
          break;
        }
      }
      final guid = photo.guid;
      if (guid == null) continue;
      final title = _photoTitle(index);
      final needsDescribe =
          title != photo.originalName ||
          photo.description != photo.originalDescription;
      if (!needsDescribe) continue;
      try {
        await widget.logger.describeLogPhoto(
          _postedReference!,
          guid,
          name: title,
          description: photo.description,
        );
        photo.originalName = title;
        photo.originalDescription = photo.description;
      } on SessionExpiredException {
        _sessionExpiredDuringUpload();
        return;
      } on Object {
        captions++;
        break;
      }
    }

    if (failed == 0 && captions == 0 && uncertain == 0) {
      final original = widget.editing?.photos ?? const <LogEditPhoto>[];
      for (final photo in original) {
        final kept = _photos.any((current) => current.guid == photo.guid);
        if (kept || _deletedPhotoGuids.contains(photo.guid)) continue;
        try {
          await widget.logger.deleteLogPhoto(_postedReference!, photo.guid);
          _deletedPhotoGuids.add(photo.guid);
        } on SessionExpiredException {
          _sessionExpiredDuringUpload();
          return;
        } on Object {
          deletes++;
          break;
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _posting = false;
      _uploading = null;
      _failedPhotos = failed;
      _failedCaptions = captions;
      _failedDeletes = deletes;
      _uncertainPhotos = uncertain;
    });
    if (!_photoFailure) _finish(typeId);
  }

  /// The session died mid-upload: the log exists, so Sign in replaces Retry.
  void _sessionExpiredDuringUpload() {
    if (!mounted) return;
    setState(() {
      _posting = false;
      _uploading = null;
      _sessionExpired = true;
    });
  }

  Future<void> _retryPhotos() async {
    final typeId = _postedTypeId;
    if (typeId == null || _postedReference == null || _posting) return;
    setState(() {
      _failedPhotos = 0;
      _failedCaptions = 0;
      _failedDeletes = 0;
      _uncertainPhotos = 0;
      _posting = true;
      _error = null;
    });
    try {
      await _syncPhotos(typeId);
    } on Object {
      if (!mounted) return;
      setState(() {
        _posting = false;
        if (!_photoFailure) _failedPhotos = 1;
      });
    }
  }

  Future<void> _pickDate() async {
    if (_locked) return;
    final now = DateTime.now();
    // A future-dated log (a Will attend) keeps its own day as the picker's end,
    // so the picker never opens after its own last date.
    final last = _isEdit && _date.isAfter(now) ? _date : now;
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(last) ? last : _date,
      firstDate: LogCacheScreen.firstSelectableDate,
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    setState(() {
      final editing = widget.editing;
      if (editing != null && _sameDay(picked, editing.date)) {
        _date = editing.date;
      } else if (!_sameDay(picked, _date)) {
        _date = logDateFor(picked, DateTime.now());
      }
    });
    _saveDraftSoon();
  }

  /// Applies the edit's photo changes, then finishes.
  Future<void> _syncEditPhotos(int typeId) async {
    if (_photos.isEmpty && widget.editing!.photos.isEmpty) {
      _finish(typeId);
      return;
    }
    setState(() {
      _postedReference = widget.editing!.code;
      _postedTypeId = typeId;
    });
    await _syncPhotos(typeId);
  }

  Future<void> _post() async {
    final typeId = _typeId;
    if (typeId == null || _posting || _confirming || _postedReference != null) {
      return;
    }
    final text = _editor.document.toPlainText().trim();
    if (text.isEmpty) {
      setState(() => _textError = 'Add a comment before posting');
      _editorKey.currentState?.requestFocus();
      return;
    }
    final type = LogType.of(typeId);
    if (type?.confirms == true) {
      setState(() => _confirming = true);
      final confirmed = await _confirm(type!);
      if (!mounted) return;
      setState(() => _confirming = false);
      if (confirmed != true) return;
    }
    if (_posting) return;
    setState(() {
      _posting = true;
      _error = null;
      _unknown = false;
    });
    final favorite = _favorite && _canFavorite;
    final includeFavorite = _profile?.isPremium == true;
    try {
      if (_isEdit) {
        await widget.logger.updateLog(
          widget.editing!.code,
          LogDraft(
            geocode: widget.cache.geocode,
            typeId: typeId,
            date: _date,
            markdown: _submittedMarkdown(),
            favorite: favorite,
            includeFavorite: includeFavorite,
            imageGuids: _keptPhotoGuids,
          ),
        );
        if (!mounted) return;
        await _syncEditPhotos(typeId);
        return;
      }
      final trackables = <TrackableAction>[
        for (final entry in _actions.entries)
          if (entry.value != TrackableActionKind.none)
            TrackableAction(entry.key, entry.value),
      ];
      final reference = await widget.logger.createLog(
        LogDraft(
          geocode: widget.cache.geocode,
          typeId: typeId,
          date: _date,
          markdown: _submittedMarkdown(),
          favorite: favorite,
          includeFavorite: includeFavorite,
          trackables: trackables,
        ),
      );
      if (!mounted) return;
      setState(() {
        _postedReference = reference;
        _postedTypeId = typeId;
      });
      _draftTimer?.cancel();
      unawaited(_clearDraft());
      if (_photos.isEmpty) {
        _finish(typeId);
        return;
      }
      await _syncPhotos(typeId);
    } on TimeoutException {
      _unknownResult(typeId);
    } on http.ClientException {
      _unknownResult(typeId);
    } on SessionExpiredException {
      if (!mounted) return;
      setState(() {
        _posting = false;
        _sessionExpired = true;
      });
    } on LogPostException catch (error) {
      if (!mounted) return;
      if (error.statusCode >= 500) {
        _unknownResult(typeId);
        return;
      }
      setState(() {
        _posting = false;
        _error = error.message;
      });
    } on SearchFailedException catch (error) {
      if (!mounted) return;
      if (error.statusCode >= 500) {
        _unknownResult(typeId);
        return;
      }
      setState(() {
        _posting = false;
        _error = requestErrorMessage(error);
      });
    } on Object catch (error) {
      if (!mounted) return;
      if (_postedReference != null) {
        setState(() {
          _posting = false;
          if (!_photoFailure) _failedPhotos = 1;
        });
        return;
      }
      setState(() {
        _posting = false;
        _error = requestErrorMessage(error);
      });
    }
  }

  void _unknownResult(int typeId) {
    if (_isEdit) {
      unawaited(_resolveEdit(typeId));
      return;
    }
    if (!mounted) return;
    setState(() {
      _posting = false;
      _unknown = true;
    });
  }

  /// Whether the site's own log already carries the whole edit, not just the
  /// text: a date-only, favourite-only or formatting-only change must not
  /// count as saved.
  bool _matchesEdit(CacheLog log, int typeId, String? dateFormat) {
    final date = parseLogVisited(
      log.date,
      dayFirst: deviceDayFirst,
      format: dateFormat,
    );
    final current = _normaliseLogMarkdown(_submittedMarkdown());
    final site = _normaliseLogMarkdown(logMarkdownFromHtml(log.text));
    final rawSite = _normaliseLogMarkdown(log.text);
    return LogType.fromName(log.type)?.id == typeId &&
        (site == current || rawSite == current) &&
        date != null &&
        date.year == _date.year &&
        date.month == _date.month &&
        date.day == _date.day &&
        log.favorite == _favorite;
  }

  String _submittedMarkdown() => logMarkdownFrom(_editor);

  static String _normaliseLogMarkdown(String value) => value
      .replaceAll('\r\n', '\n')
      .replaceAll(RegExp(r'[ \t]+$', multiLine: true), '')
      .trim();

  Future<String?> _loadDateFormat() async {
    final known = _siteDateFormat ?? _profile?.dateFormat;
    if (known != null) return known;
    _siteDateFormat = await siteDateFormatOf(widget.logger);
    return _siteDateFormat;
  }

  /// After an unknown edit, my logs say whether it landed.
  Future<void> _resolveEdit(int typeId) async {
    final details = widget.details;
    if (details != null) {
      final dateFormat = await _loadDateFormat();
      try {
        final logs = await allMyLogs(widget.logger, details);
        final mine = logs.where((log) => log.code == widget.editing!.code);
        if (mine.isNotEmpty && _matchesEdit(mine.first, typeId, dateFormat)) {
          if (!mounted) return;
          await _syncEditPhotos(typeId);
          return;
        }
      } on Object {
        // The re-read failed too. The result stays unknown.
      }
    }
    if (!mounted) return;
    setState(() {
      _posting = false;
      _unknown = true;
    });
  }

  Future<bool?> _confirm(LogType type) {
    final (title, content) = switch (type.id) {
      5 => ('Archive this cache?', 'Other cachers will no longer see it.'),
      7 => (
        'Ask for this cache to be reviewed?',
        'A volunteer reviewer will check this cache.',
      ),
      _ => (
        'Report a problem?',
        'This tells the cache owner that the cache needs attention.',
      ),
    };
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Post'),
          ),
        ],
      ),
    );
  }

  Future<void> _postAgain() async {
    final again = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Post again?'),
        content: const Text(
          'If the first log was posted, this makes a second one.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel', key: ValueKey('cancel-again')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Post again'),
          ),
        ],
      ),
    );
    if (again != true || !mounted) return;
    setState(() => _unknown = false);
    await _post();
  }

  Future<void> _checkOnSite() async {
    final open = widget.openUrl;
    if (open == null) return;
    final opened = await open(
      Uri.parse('https://www.geocaching.com/geocache/${widget.cache.geocode}'),
    );
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Could not open the site')));
  }

  /// Saves the draft, leaves the form, then runs the app's expiry path: the
  /// welcome screen must not end up under an open form.
  void _signIn() {
    final expired = widget.onSessionExpired;
    _draftTimer?.cancel();
    final postedTypeId = _postedTypeId;
    if (postedTypeId != null) {
      Navigator.of(context).pop(postedTypeId);
    } else {
      unawaited(_saveDraftNow());
      Navigator.of(context).pop();
    }
    expired?.call();
  }

  Future<void> _close() async {
    if (_posting || _closing) return;
    _closing = true;
    if (_postedReference != null) {
      final typeId = _postedTypeId;
      if (typeId != null) {
        _finish(typeId);
      } else {
        Navigator.of(context).pop();
      }
      return;
    }
    if (!_dirty) {
      _draftTimer?.cancel();
      if (_info != null) await _clearDraft();
      if (!mounted) return;
      Navigator.of(context).pop();
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard this log?'),
        content: const Text('Your text will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      _discard();
      return;
    }
    _closing = false;
  }

  @override
  Widget build(BuildContext context) {
    final types = _types;
    final bar = _bottomBar(types);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Log cache'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: () => unawaited(_close()),
          ),
        ),
        // The bar lives in the body, so the keyboard lifts it above itself
        // instead of covering it.
        body: Stack(
          children: [
            Column(
              children: [
                Expanded(child: _body(types)),
                ?bar,
              ],
            ),
            if (_finishing) _successOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _successOverlay() {
    final theme = Theme.of(context);
    final label = _isEdit ? 'Saved' : 'Log posted';
    return Positioned.fill(
      child: AbsorbPointer(
        child: ColoredBox(
          color: theme.colorScheme.surface.withValues(alpha: 0.86),
          child: Center(
            child: Semantics(
              liveRegion: true,
              label: label,
              child: ExcludeSemantics(
                child: TweenAnimationBuilder<double>(
                  key: const ValueKey('log-success'),
                  tween: Tween(begin: 0, end: 1),
                  duration: AppMotion.durationOf(context, AppMotion.emphasized),
                  curve: AppMotion.spring,
                  builder: (context, t, child) => Opacity(
                    opacity: t.clamp(0.0, 1.0).toDouble(),
                    child: Transform.scale(scale: 0.7 + 0.3 * t, child: child),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 36,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        label,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(List<LogType> types) {
    if (_loading) return _page(_opening());
    if (_sessionExpired && _info == null) return _page(_sessionNotice());
    if (_infoError != null) {
      return _page(
        ErrorCard(message: _infoError!, onRetry: () => unawaited(_loadForm())),
      );
    }
    if (types.isEmpty) return _page(_noTypes());
    return _form(types);
  }

  /// The cache strip, then the state: the cache being logged never leaves.
  Widget _page(Widget child) {
    return _centred(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: _cacheStrip(),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }

  Widget _opening() {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _spinner,
            const SizedBox(width: 8),
            Text(
              'Opening the log form…',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sessionNotice() {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Your session has expired. Sign in again to log this cache.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _signIn, child: const Text('Sign in')),
        ],
      ),
    );
  }

  Widget _noTypes() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Text('The site does not offer a log for this cache.'),
    );
  }

  Widget _form(List<LogType> types) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelLarge?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final tiles = LogType.tiles(types);
    final mainTypes = [
      for (final type in tiles)
        if (!LogType.isOwnerOnly(type.id)) type,
    ];
    final ownerTypes = [
      for (final type in tiles)
        if (LogType.isOwnerOnly(type.id)) type,
    ];
    final selected = _typeId == 7 && tiles.any((type) => type.id == 45)
        ? 45
        : _typeId;
    final problem = LogProblem.byCode(_problem);
    return _centred(
      ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _cacheStrip(),
          const SizedBox(height: 8),
          if (_offlineDraft) ...[
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                leading: const Icon(Icons.cloud_off_outlined),
                title: const Text('Offline. Showing your saved draft.'),
                trailing: TextButton(
                  onPressed: () => unawaited(_loadForm()),
                  child: const Text('Retry'),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          const Divider(height: 1),
          const SizedBox(height: 16),
          Text('What happened?', style: style),
          const SizedBox(height: 8),
          LogTypeGrid(
            types: mainTypes,
            selected: selected,
            onSelected: _selectType,
            enabled: !_locked,
          ),
          if (ownerTypes.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Text('As the owner', style: style),
                const SizedBox(width: 8),
                const Expanded(child: Divider(height: 1)),
              ],
            ),
            const SizedBox(height: 8),
            LogTypeGrid(
              types: ownerTypes,
              selected: selected,
              onSelected: _selectType,
              enabled: !_locked,
            ),
          ],
          const SizedBox(height: 24),
          ListTile(
            key: const ValueKey('log-date'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today_outlined),
            title: const Text('Date'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [Text(_dateLabel), const Icon(Icons.chevron_right)],
            ),
            onTap: () => unawaited(_pickDate()),
          ),
          const SizedBox(height: 24),
          Text('Log', style: style),
          const SizedBox(height: 8),
          if (problem != null) ...[
            _problemRow(problem),
            const SizedBox(height: 8),
          ],
          LogEditor(
            key: _editorKey,
            controller: _editor,
            enabled: !_locked,
            onChanged: _onChanged,
            placeholder: problemHintForType(_typeId) ?? 'Tell your story',
          ),
          if (_textError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _textError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          if (_canFavorite)
            SwitchListTile(
              key: const ValueKey('favorite'),
              contentPadding: EdgeInsets.zero,
              value: _favorite,
              onChanged: _locked
                  ? null
                  : (value) {
                      setState(() => _favorite = value);
                      _saveDraftSoon();
                    },
              secondary: Icon(
                PhosphorIconsFill.heart,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              title: const Text('Add a favourite point'),
              subtitle: Text(_favoriteSubtitle),
            ),
          const SizedBox(height: 24),
          Text(
            _photos.isEmpty ? 'Photos' : 'Photos · ${_photos.length}',
            style: style,
          ),
          const SizedBox(height: 8),
          LogPhotoGrid(
            photos: [
              for (final photo in _photos)
                LogPhotoTile(
                  bytes: photo.bytes,
                  url: photo.url,
                  name: photo.name,
                  description: photo.description,
                ),
            ],
            onAdd: _locked ? null : () => unawaited(_addPhoto()),
            onEdit: (index) => unawaited(_editPhoto(index)),
            onRemove: _removePhoto,
            atLimit: _photos.length >= 10,
          ),
          if (!_isEdit &&
              (_trackables.isNotEmpty ||
                  _loadingTrackables ||
                  _trackablesError != null)) ...[
            const SizedBox(height: 24),
            Text('Trackables', style: style),
            const SizedBox(height: 8),
            LogTrackables(
              trackables: _trackables,
              actions: _actions,
              onChanged: _setTrackable,
              loading: _loadingTrackables,
              error: _trackablesError,
              onRetry: () => unawaited(_loadAllTrackables()),
            ),
          ],
        ],
      ),
    );
  }

  Widget _problemRow(LogProblem problem) {
    final theme = Theme.of(context);
    final warn = problem.archive;
    final ink = warn
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.onSurfaceVariant;
    return Material(
      color: warn
          ? theme.colorScheme.errorContainer
          : theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: warn
              ? theme.colorScheme.errorContainer
              : theme.colorScheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        label: '${problem.label}. Change',
        onTap: _locked ? null : () => unawaited(_openProblems()),
        excludeSemantics: true,
        child: InkWell(
          onTap: _locked ? null : () => unawaited(_openProblems()),
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(problem.icon, size: 15, color: ink),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      problem.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    'Change',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: warn ? ink : theme.colorScheme.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// On a landscape phone or a tablet the form keeps a readable measure in the
  /// middle instead of stretching a phone layout across the glass.
  Widget _centred(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _formMaxWidth),
      child: child,
    ),
  );

  Widget _cacheStrip() {
    final theme = Theme.of(context);
    final style = pinStyleFor(widget.cache.typeId);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: CacheGlyph(style: style, size: 18, color: style.color),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.cache.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                widget.cache.geocode,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget? _bottomBar(List<LogType> types) {
    if (_loading) return null;
    if (_sessionExpired) {
      // With nothing loaded the body owns the message and the action.
      return _info == null ? null : _signInBar();
    }
    if (types.isEmpty) {
      if (_info == null) return null;
      return _actionBar(
        child: FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      );
    }
    return _actionBar(
      message: _message(),
      child: FilledButton(onPressed: _primaryAction(), child: _primaryChild()),
    );
  }

  VoidCallback? _primaryAction() {
    if (_photoFailure) {
      final typeId = _postedTypeId;
      return () {
        if (typeId != null) _finish(typeId);
      };
    }
    if (_posting || _unknown || _sessionExpired) return null;
    return _post;
  }

  Widget _primaryChild() {
    if (_photoFailure) return const Text('Done');
    if (!_posting) return Text(_buttonLabel);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [_spinner, const SizedBox(width: 12), Text(_postingLabel)],
    );
  }

  Widget _barFrame(Widget child) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _formMaxWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  Widget _signInBar() {
    final theme = Theme.of(context);
    return _barFrame(
      Row(
        children: [
          Expanded(
            child: Text(
              _postedReference == null
                  ? 'Your session has expired. Sign in again to post.'
                  : 'Log posted. Sign in again to upload the photos.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          TextButton(onPressed: _signIn, child: const Text('Sign in')),
        ],
      ),
    );
  }

  Widget _actionBar({Widget? message, required Widget child}) {
    return _barFrame(
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null) ...[message, const SizedBox(height: 8)],
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: child,
          ),
        ],
      ),
    );
  }

  Widget? _message() {
    final theme = Theme.of(context);
    if (_photoFailure) {
      final parts = <String>[
        if (_failedPhotos > 0)
          '$_failedPhotos ${_failedPhotos == 1 ? 'photo' : 'photos'} did not upload.',
        if (_failedCaptions > 0)
          '$_failedCaptions ${_failedCaptions == 1 ? "photo's details" : "photos' details"} did not save.',
        if (_failedDeletes > 0)
          '$_failedDeletes ${_failedDeletes == 1 ? 'photo' : 'photos'} could not be removed.',
        if (_uncertainPhotos > 0)
          '$_uncertainPhotos ${_uncertainPhotos == 1 ? 'photo' : 'photos'} may have uploaded.',
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_isEdit ? 'Log saved.' : 'Log posted.'} ${parts.join(' ')}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (_photoRetryable)
            TextButton(
              onPressed: () => unawaited(_retryPhotos()),
              child: const Text('Retry photos'),
            ),
        ],
      );
    }
    if (_error != null) {
      return Text(
        _error!,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.error,
        ),
      );
    }
    if (_unknown) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isEdit
                ? 'The site did not say whether that saved. Check the cache before trying again.'
                : 'The log may have been posted. Check the cache before posting again.',
            style: theme.textTheme.bodyMedium,
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => unawaited(_checkOnSite()),
                child: const Text('Check on the site'),
              ),
              if (!_isEdit)
                TextButton(
                  onPressed: () => unawaited(_postAgain()),
                  child: const Text('Post again'),
                ),
            ],
          ),
        ],
      );
    }
    return null;
  }
}

class _PhotoDetailsDialog extends StatefulWidget {
  const _PhotoDetailsDialog({required this.name, required this.description});

  final String name;
  final String description;

  @override
  State<_PhotoDetailsDialog> createState() => _PhotoDetailsDialogState();
}

class _PhotoDetailsDialogState extends State<_PhotoDetailsDialog> {
  late final _name = TextEditingController(text: widget.name);
  late final _description = TextEditingController(text: widget.description);

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Photo details'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            maxLength: 50,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          TextField(
            controller: _description,
            maxLength: 125,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((
            name: _name.text.trim(),
            description: _description.text.trim(),
          )),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _DraftPhoto {
  _DraftPhoto(Uint8List this.bytes)
    : url = null,
      name = '',
      description = '',
      originalName = '',
      originalDescription = '',
      uploaded = false;

  _DraftPhoto.existing({
    required this.guid,
    required this.url,
    this.name = '',
    this.description = '',
  }) : bytes = null,
       originalName = name,
       originalDescription = description,
       uploaded = true;

  final Uint8List? bytes;
  final String? url;
  String name;
  String description;
  String originalName;
  String originalDescription;
  String? guid;
  bool uploaded;
  bool uncertain = false;
}
