import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/document_state.dart';
import '../services/saf_service.dart';

class DocumentEditorHandles {
  const DocumentEditorHandles({
    required this.state,
    required this.textController,
    required this.undoController,
    required this.scrollController,
    required this.focusNode,
  });

  final DocumentState state;
  final TextEditingController textController;
  final UndoHistoryController undoController;
  final ScrollController scrollController;
  final FocusNode focusNode;
}

class _DocumentSession {
  _DocumentSession({
    required this.state,
    required this.onTextChanged,
  })  : textController = TextEditingController.fromValue(
          TextEditingValue(
            text: state.content,
            selection: const TextSelection.collapsed(offset: 0),
          ),
        ),
        undoController = UndoHistoryController(),
        scrollController = ScrollController(),
        focusNode = FocusNode(debugLabel: 'editor_${state.id}') {
    textController.addListener(onTextChanged);
  }

  DocumentState state;
  final TextEditingController textController;
  final UndoHistoryController undoController;
  final ScrollController scrollController;
  final FocusNode focusNode;
  final VoidCallback onTextChanged;

  DocumentEditorHandles get handles => DocumentEditorHandles(
        state: state,
        textController: textController,
        undoController: undoController,
        scrollController: scrollController,
        focusNode: focusNode,
      );

  Timer? autoSaveTimer;
  bool suppressTextListener = false;
  bool isSavingInFlight = false;
  bool saveQueuedAfterFlight = false;

  void replaceText(String content) {
    suppressTextListener = true;
    textController.value = TextEditingValue(
      text: content,
      selection: const TextSelection.collapsed(offset: 0),
    );
    if (scrollController.hasClients) {
      scrollController.jumpTo(0);
    }
    suppressTextListener = false;
  }

  void cancelAutoSaveTimer() {
    autoSaveTimer?.cancel();
    autoSaveTimer = null;
  }

  void dispose() {
    cancelAutoSaveTimer();
    textController.removeListener(onTextChanged);
    textController.dispose();
    undoController.dispose();
    scrollController.dispose();
    focusNode.dispose();
  }
}

class DocumentController extends ChangeNotifier {
  DocumentController({
    required this.platformService,
    this.autoSaveDelay = const Duration(milliseconds: 800),
  }) {
    _addSession(_createUntitledSession());
  }

  final PlatformDocumentService platformService;
  final Duration autoSaveDelay;

  final List<_DocumentSession> _sessions = <_DocumentSession>[];
  int _activeIndex = 0;
  int _nextIdCounter = 1;
  StreamSubscription<String>? _incomingUriSub;

  _DocumentSession get _activeSession => _sessions[_activeIndex];

  List<DocumentState> get documents =>
      List<DocumentState>.unmodifiable(_sessions.map((s) => s.state));

  List<DocumentEditorHandles> get editorHandles =>
      List<DocumentEditorHandles>.unmodifiable(_sessions.map((s) => s.handles));

  int get activeIndex => _activeIndex;

  String get activeDocumentId => _activeSession.state.id;

  DocumentState get state => _activeSession.state;

  TextEditingController get textController => _activeSession.textController;

  UndoHistoryController get undoController => _activeSession.undoController;

  ScrollController get scrollController => _activeSession.scrollController;

  FocusNode get focusNode => _activeSession.focusNode;

  Future<void> initialize() async {
    _incomingUriSub = platformService.incomingUriStream.listen((uri) {
      unawaited(openFromUri(uri));
    });

    try {
      final initialUri = await platformService.getInitialUri();
      if (initialUri != null && initialUri.isNotEmpty) {
        await openFromUri(initialUri);
      }
    } catch (e) {
      _updateSessionState(
        _activeSession,
        _activeSession.state.copyWith(
          saveStatus: SaveStatus.error,
          errorMessage: 'Could not open incoming file: $e',
        ),
      );
    }
  }

  void selectDocument(String id) {
    final index = _sessions.indexWhere((s) => s.state.id == id);
    if (index == -1 || index == _activeIndex) return;
    _activeIndex = index;
    notifyListeners();
  }

  void selectNextDocument() {
    if (_sessions.length <= 1) return;
    _activeIndex = (_activeIndex + 1) % _sessions.length;
    notifyListeners();
  }

  void selectPreviousDocument() {
    if (_sessions.length <= 1) return;
    _activeIndex = (_activeIndex - 1 + _sessions.length) % _sessions.length;
    notifyListeners();
  }

  void newDocument() {
    final session = _createUntitledSession();
    _addSession(session);
    _activeIndex = _sessions.length - 1;
    notifyListeners();
  }

  Future<bool> openDocument() async {
    try {
      final result = await platformService.openDocument();
      if (result == null) return false;
      _openLoadedResult(result);
      return true;
    } catch (e) {
      _updateSessionState(
        _activeSession,
        _activeSession.state.copyWith(
          saveStatus: SaveStatus.error,
          errorMessage: 'Failed to open file: $e',
        ),
      );
      return false;
    }
  }

  Future<bool> openFromUri(String uri) async {
    final existingIndex = _sessions.indexWhere((s) => s.state.uri == uri);
    if (existingIndex != -1) {
      _activeIndex = existingIndex;
      notifyListeners();
      return true;
    }

    try {
      final result = await platformService.readDocument(uri);
      _openLoadedResult(result);
      return true;
    } catch (e) {
      _updateSessionState(
        _activeSession,
        _activeSession.state.copyWith(
          saveStatus: SaveStatus.error,
          errorMessage: 'Failed to open file: $e',
        ),
      );
      return false;
    }
  }

  Future<bool> save() => saveDocument(activeDocumentId);

  Future<bool> saveDocument(String id) async {
    final session = _findSession(id);
    if (session == null) return false;
    if (session.state.hasBackingFile && !session.state.isReadOnly) {
      return _writeSessionToBackingFile(session);
    }
    return saveAsDocument(id);
  }

  Future<bool> saveAs() => saveAsDocument(activeDocumentId);

  Future<bool> saveAsDocument(String id) async {
    final session = _findSession(id);
    if (session == null) return false;
    session.cancelAutoSaveTimer();
    final content = session.textController.text;
    try {
      final result = await platformService.createDocument(
        suggestedName: session.state.displayName,
        content: content,
      );
      if (result == null) return false;
      _updateSessionState(
        session,
        DocumentState(
          id: session.state.id,
          uri: result.uri,
          displayName: result.displayName,
          content: content,
          saveStatus: SaveStatus.saved,
          isReadOnly: false,
        ),
      );
      return true;
    } catch (e) {
      _updateSessionState(
        session,
        session.state.copyWith(
          saveStatus: SaveStatus.error,
          errorMessage: 'Failed to save file: $e',
        ),
      );
      return false;
    }
  }

  bool needsSavePromptBeforeClosing(String id) {
    final session = _findSession(id);
    if (session == null) return false;
    if (!session.state.hasUnsavedChanges) return false;
    return !session.state.hasBackingFile || session.state.isReadOnly;
  }

  bool get needsSavePromptBeforeReplacing =>
      needsSavePromptBeforeClosing(activeDocumentId);

  Future<void> closeDocument(String id) async {
    final index = _sessions.indexWhere((s) => s.state.id == id);
    if (index == -1) return;

    final session = _sessions[index];
    await _flushSessionAutoSave(session);

    final currentIndex = _sessions.indexOf(session);
    if (currentIndex == -1) return;

    session.dispose();
    _sessions.removeAt(currentIndex);

    if (_sessions.isEmpty) {
      _addSession(_createUntitledSession());
      _activeIndex = 0;
    } else if (_activeIndex >= _sessions.length) {
      _activeIndex = _sessions.length - 1;
    } else if (currentIndex < _activeIndex) {
      _activeIndex -= 1;
    }
    notifyListeners();
  }

  Future<void> flushAutoSave() async {
    await Future.wait(_sessions.map(_flushSessionAutoSave));
  }

  Future<void> exportPdf(String html) async {
    await platformService.exportPdf(
      html: html,
      jobName: _activeSession.state.displayName,
    );
  }

  DocumentState? documentById(String id) => _findSession(id)?.state;

  _DocumentSession? _findSession(String id) {
    for (final session in _sessions) {
      if (session.state.id == id) return session;
    }
    return null;
  }

  String _nextUntitledName() {
    final existingNames = _sessions.map((s) => s.state.displayName).toSet();
    if (!existingNames.contains('Untitled.adoc')) {
      return 'Untitled.adoc';
    }
    var n = 2;
    while (existingNames.contains('Untitled $n.adoc')) {
      n++;
    }
    return 'Untitled $n.adoc';
  }

  _DocumentSession _createUntitledSession() {
    final id = 'doc_${_nextIdCounter++}';
    final state = DocumentState(
      id: id,
      displayName: _nextUntitledName(),
    );
    late final _DocumentSession session;
    session = _DocumentSession(
      state: state,
      onTextChanged: () => _handleTextChanged(session),
    );
    return session;
  }

  _DocumentSession _createLoadedSession(SafDocumentResult result) {
    final id = 'doc_${_nextIdCounter++}';
    final state = DocumentState(
      id: id,
      uri: result.uri,
      displayName: result.displayName,
      content: result.content,
      saveStatus: SaveStatus.saved,
      isReadOnly: result.isReadOnly,
    );
    late final _DocumentSession session;
    session = _DocumentSession(
      state: state,
      onTextChanged: () => _handleTextChanged(session),
    );
    return session;
  }

  void _addSession(_DocumentSession session) {
    _sessions.add(session);
  }

  void _openLoadedResult(SafDocumentResult result) {
    final existingIndex = _sessions.indexWhere((s) => s.state.uri == result.uri);
    if (existingIndex != -1) {
      _activeIndex = existingIndex;
      notifyListeners();
      return;
    }

    if (_sessions.length == 1 && _sessions.first.state.isEmptyUntitled) {
      final placeholder = _sessions.first;
      placeholder.cancelAutoSaveTimer();
      placeholder.replaceText(result.content);
      placeholder.state = DocumentState(
        id: placeholder.state.id,
        uri: result.uri,
        displayName: result.displayName,
        content: result.content,
        saveStatus: SaveStatus.saved,
        isReadOnly: result.isReadOnly,
      );
      _activeIndex = 0;
      notifyListeners();
      return;
    }

    final session = _createLoadedSession(result);
    _addSession(session);
    _activeIndex = _sessions.length - 1;
    notifyListeners();
  }

  void _handleTextChanged(_DocumentSession session) {
    if (session.suppressTextListener) return;
    final currentText = session.textController.text;
    if (currentText == session.state.content) return;

    _updateSessionState(
      session,
      session.state.copyWith(
        content: currentText,
        saveStatus: SaveStatus.unsaved,
        clearError: true,
      ),
    );

    if (session.state.hasBackingFile && !session.state.isReadOnly) {
      _scheduleAutoSave(session);
    }
  }

  void _scheduleAutoSave(_DocumentSession session) {
    session.cancelAutoSaveTimer();
    session.autoSaveTimer = Timer(autoSaveDelay, () {
      unawaited(_writeSessionToBackingFile(session));
    });
  }

  Future<void> _flushSessionAutoSave(_DocumentSession session) async {
    if (session.autoSaveTimer?.isActive ?? false) {
      session.cancelAutoSaveTimer();
      await _writeSessionToBackingFile(session);
    } else if (session.state.hasBackingFile &&
        !session.state.isReadOnly &&
        session.state.saveStatus == SaveStatus.unsaved) {
      await _writeSessionToBackingFile(session);
    }
  }

  Future<bool> _writeSessionToBackingFile(_DocumentSession session) async {
    final uri = session.state.uri;
    if (uri == null || uri.isEmpty || session.state.isReadOnly) return false;

    if (session.isSavingInFlight) {
      session.saveQueuedAfterFlight = true;
      return false;
    }

    session.isSavingInFlight = true;
    final contentSnapshot = session.textController.text;
    _updateSessionState(
      session,
      session.state.copyWith(saveStatus: SaveStatus.saving, clearError: true),
    );

    try {
      await platformService.writeDocument(uri, contentSnapshot);
      if (!_sessions.contains(session)) return true;
      final stillMatches =
          session.textController.text == contentSnapshot && session.state.uri == uri;
      _updateSessionState(
        session,
        session.state.copyWith(
          saveStatus: stillMatches ? SaveStatus.saved : SaveStatus.unsaved,
          clearError: true,
        ),
      );
      return true;
    } catch (e) {
      if (!_sessions.contains(session)) return false;
      _updateSessionState(
        session,
        session.state.copyWith(
          saveStatus: SaveStatus.error,
          errorMessage: 'Auto-save failed: $e',
        ),
      );
      return false;
    } finally {
      session.isSavingInFlight = false;
      if (session.saveQueuedAfterFlight) {
        session.saveQueuedAfterFlight = false;
        if (_sessions.contains(session) &&
            session.state.hasBackingFile &&
            !session.state.isReadOnly &&
            session.state.saveStatus == SaveStatus.unsaved) {
          unawaited(_writeSessionToBackingFile(session));
        }
      }
    }
  }

  void _updateSessionState(_DocumentSession session, DocumentState newState) {
    session.state = newState;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_incomingUriSub?.cancel());
    for (final session in _sessions) {
      session.dispose();
    }
    _sessions.clear();
    super.dispose();
  }
}
