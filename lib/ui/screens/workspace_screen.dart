import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../controllers/document_controller.dart';
import '../../models/document_state.dart';
import '../../services/settings_service.dart';
import '../adaptive/layout_breakpoints.dart';
import '../widgets/documents_drawer.dart';
import '../widgets/editor_pane.dart';
import '../widgets/preview_pane.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({
    super.key,
    required this.documentController,
    required this.settingsService,
  });

  final DocumentController documentController;
  final SettingsService settingsService;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<PreviewPaneState> _previewKey = GlobalKey<PreviewPaneState>();

  bool _showMobilePreview = false;
  double _splitRatio = 0.5;
  bool? _dockedSidebarExpanded;
  String? _lastActiveDocumentId;

  static const double _dockedSidebarWidth = 260;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastActiveDocumentId = widget.documentController.activeDocumentId;
    _scheduleEditorFocus(isSplitLayout: true);
  }

  void _scheduleEditorFocus({required bool isSplitLayout}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (isSplitLayout || !_showMobilePreview) {
        widget.documentController.focusNode.requestFocus();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(widget.documentController.flushAutoSave());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _isDockedSidebarVisible(int documentCount) {
    return _dockedSidebarExpanded ?? (documentCount > 1);
  }

  void _toggleDocumentsDrawer(AdaptiveLayoutInfo layout, int documentCount) {
    if (layout.supportsDockedSidebar) {
      setState(() {
        _dockedSidebarExpanded = !_isDockedSidebarVisible(documentCount);
      });
    } else {
      final scaffold = _scaffoldKey.currentState;
      if (scaffold == null) return;
      if (scaffold.isDrawerOpen) {
        scaffold.closeDrawer();
      } else {
        scaffold.openDrawer();
      }
    }
  }

  Future<bool> _confirmCloseIfNeeded(String documentId) async {
    if (!widget.documentController.needsSavePromptBeforeClosing(documentId)) {
      return true;
    }

    final doc = widget.documentController.documentById(documentId);
    final name = doc?.displayName ?? 'Untitled.adoc';

    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Unsaved changes'),
        content: Text(
          '"$name" has not been saved yet. What would you like to do?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop('cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('discard'),
            child: const Text('Discard'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (choice == 'discard') return true;
    if (choice == 'save') {
      return widget.documentController.saveDocument(documentId);
    }
    return false;
  }

  void _handleNew({bool closeModalDrawer = false}) {
    widget.documentController.newDocument();
    if (_showMobilePreview) {
      setState(() => _showMobilePreview = false);
    }
    if (closeModalDrawer) {
      _scaffoldKey.currentState?.closeDrawer();
    }
  }

  Future<void> _handleOpen({bool closeModalDrawer = false}) async {
    if (closeModalDrawer) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    await widget.documentController.openDocument();
  }

  Future<void> _handleCloseDocument(String documentId) async {
    if (!await _confirmCloseIfNeeded(documentId)) return;
    await widget.documentController.closeDocument(documentId);
  }

  Future<void> _handleSave() async {
    await widget.documentController.save();
  }

  Future<void> _handleSaveAs() async {
    await widget.documentController.saveAs();
  }

  Future<void> _handleExportPdf() async {
    try {
      final previewState = _previewKey.currentState;
      final html = previewState != null
          ? await previewState.getExportHtml()
          : '';
      if (html.isEmpty) return;
      await widget.documentController.exportPdf(html);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF export failed: $e')),
      );
    }
  }

  Future<void> _showThemePicker() async {
    final current = widget.settingsService.themeMode;
    final selected = await showDialog<ThemeMode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Appearance'),
        children: [
          _themeOption(context, ThemeMode.system, 'System default', current),
          _themeOption(context, ThemeMode.light, 'Light', current),
          _themeOption(context, ThemeMode.dark, 'Dark', current),
        ],
      ),
    );
    if (selected != null) {
      await widget.settingsService.setThemeMode(selected);
    }
  }

  Widget _themeOption(
    BuildContext context,
    ThemeMode mode,
    String label,
    ThemeMode current,
  ) {
    return SimpleDialogOption(
      onPressed: () => Navigator.of(context).pop(mode),
      child: Row(
        children: [
          Icon(
            current == mode
                ? Icons.radio_button_checked
                : Icons.radio_button_off,
            size: 20,
          ),
          const SizedBox(width: 12),
          Text(label),
        ],
      ),
    );
  }

  String _statusLabel(DocumentState doc) {
    if (doc.isReadOnly) return 'Read-only (Save As to edit)';
    return switch (doc.saveStatus) {
      SaveStatus.idle => doc.hasBackingFile ? 'Saved' : 'New document',
      SaveStatus.unsaved => doc.hasBackingFile ? 'Unsaved…' : 'Unsaved draft',
      SaveStatus.saving => 'Saving…',
      SaveStatus.saved => 'Saved',
      SaveStatus.error => doc.errorMessage ?? 'Save error',
    };
  }

  @override
  Widget build(BuildContext context) {
    final layout = AdaptiveLayoutInfo.fromMediaQuery(MediaQuery.of(context));
    final brightness = Theme.of(context).brightness;

    return ListenableBuilder(
      listenable: widget.documentController,
      builder: (context, _) {
        final documents = widget.documentController.documents;
        final editorHandles = widget.documentController.editorHandles;
        final activeIndex = widget.documentController.activeIndex;
        final doc = widget.documentController.state;
        if (_lastActiveDocumentId != doc.id) {
          _lastActiveDocumentId = doc.id;
          _scheduleEditorFocus(isSplitLayout: layout.isSplitLayout);
        }
        final showDockedSidebar =
            layout.supportsDockedSidebar && _isDockedSidebarVisible(documents.length);

        final editor = IndexedStack(
          index: activeIndex,
          children: [
            for (final handle in editorHandles)
              EditorPane(
                key: ValueKey<String>('editor_pane_${handle.state.id}'),
                documentId: handle.state.id,
                controller: handle.textController,
                undoController: handle.undoController,
                scrollController: handle.scrollController,
                sizeClass: layout.sizeClass,
                focusNode: handle.focusNode,
              ),
          ],
        );
        final preview = PreviewPane(
          key: _previewKey,
          source: doc.content,
          brightness: brightness,
        );

        final drawerContent = DocumentsDrawer(
          key: const ValueKey<String>('documents_drawer'),
          documents: documents,
          activeDocumentId: doc.id,
          onSelect: (id) {
            widget.documentController.selectDocument(id);
            if (!layout.supportsDockedSidebar) {
              _scaffoldKey.currentState?.closeDrawer();
            }
          },
          onClose: (id) => unawaited(_handleCloseDocument(id)),
          onNew: () => _handleNew(closeModalDrawer: !layout.supportsDockedSidebar),
          onOpen: () => unawaited(
            _handleOpen(closeModalDrawer: !layout.supportsDockedSidebar),
          ),
        );

        final mainContent = layout.isSplitLayout
            ? _buildSplitBody(layout, editor, preview)
            : IndexedStack(
                index: _showMobilePreview ? 1 : 0,
                children: [editor, preview],
              );

        return CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.keyN, control: true):
                _handleNew,
            const SingleActivator(LogicalKeyboardKey.keyO, control: true): () =>
                unawaited(_handleOpen()),
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
                unawaited(_handleSave()),
            const SingleActivator(LogicalKeyboardKey.keyP, control: true): () =>
                unawaited(_handleExportPdf()),
            const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
                _toggleDocumentsDrawer(layout, documents.length),
            const SingleActivator(LogicalKeyboardKey.keyW, control: true): () =>
                unawaited(_handleCloseDocument(doc.id)),
            const SingleActivator(LogicalKeyboardKey.tab, control: true):
                widget.documentController.selectNextDocument,
            const SingleActivator(
              LogicalKeyboardKey.tab,
              control: true,
              shift: true,
            ): widget.documentController.selectPreviousDocument,
          },
          child: Scaffold(
            key: _scaffoldKey,
            drawer: layout.supportsDockedSidebar
                ? null
                : Drawer(child: drawerContent),
            appBar: AppBar(
              leading: IconButton(
                key: const ValueKey<String>('documents_drawer_button'),
                tooltip: layout.supportsDockedSidebar
                    ? 'Toggle documents sidebar (Ctrl+B)'
                    : 'Open documents (${documents.length})',
                icon: Badge(
                  isLabelVisible:
                      !showDockedSidebar && documents.length > 1,
                  label: Text('${documents.length}'),
                  child: Icon(
                    showDockedSidebar ? Icons.menu_open : Icons.menu,
                  ),
                ),
                onPressed: () => _toggleDocumentsDrawer(layout, documents.length),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    doc.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    _statusLabel(doc),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: doc.saveStatus == SaveStatus.error
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
              actions: [
                if (layout.showPreviewButton)
                  IconButton(
                    key: const ValueKey<String>('preview_toggle_button'),
                    tooltip: _showMobilePreview ? 'Edit' : 'Preview',
                    icon: Icon(
                      _showMobilePreview
                          ? Icons.edit_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () {
                      setState(() => _showMobilePreview = !_showMobilePreview);
                    },
                  ),
                IconButton(
                  tooltip: 'Open (Ctrl+O)',
                  icon: const Icon(Icons.folder_open_outlined),
                  onPressed: _handleOpen,
                ),
                IconButton(
                  tooltip: 'New (Ctrl+N)',
                  icon: const Icon(Icons.note_add_outlined),
                  onPressed: _handleNew,
                ),
                PopupMenuButton<String>(
                  tooltip: 'More options',
                  onSelected: (value) {
                    switch (value) {
                      case 'save':
                        unawaited(_handleSave());
                      case 'save_as':
                        unawaited(_handleSaveAs());
                      case 'close':
                        unawaited(_handleCloseDocument(doc.id));
                      case 'export_pdf':
                        unawaited(_handleExportPdf());
                      case 'theme':
                        unawaited(_showThemePicker());
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'save',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.save_outlined),
                        title: Text('Save'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'save_as',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.save_as_outlined),
                        title: Text('Save As…'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'close',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.close),
                        title: Text('Close document'),
                      ),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'export_pdf',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.picture_as_pdf_outlined),
                        title: Text('Export to PDF'),
                      ),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'theme',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.brightness_6_outlined),
                        title: Text('Theme'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: showDockedSidebar
                  ? Row(
                      children: [
                        SizedBox(
                          key: const ValueKey<String>('docked_documents_sidebar'),
                          width: _dockedSidebarWidth,
                          child: drawerContent,
                        ),
                        const VerticalDivider(width: 1, thickness: 1),
                        Expanded(child: mainContent),
                      ],
                    )
                  : mainContent,
            ),
          ),
        );
      },
    );
  }

  Widget _buildSplitBody(
    AdaptiveLayoutInfo layout,
    Widget editor,
    Widget preview,
  ) {
    final hinge = layout.verticalHingeBounds;
    if (hinge != null) {
      return Row(
        children: [
          SizedBox(width: hinge.left, child: editor),
          SizedBox(width: hinge.width),
          Expanded(child: preview),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        const dividerWidth = 8.0;
        final availableWidth =
            (totalWidth - dividerWidth).clamp(0.0, double.infinity);
        final leftWidth = availableWidth * _splitRatio;

        return Row(
          children: [
            SizedBox(width: leftWidth, child: editor),
            MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (details) {
                  if (availableWidth <= 0) return;
                  setState(() {
                    _splitRatio = ((leftWidth + details.delta.dx) / availableWidth)
                        .clamp(0.3, 0.7);
                  });
                },
                child: SizedBox(
                  width: dividerWidth,
                  child: Center(
                    child: VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: preview),
          ],
        );
      },
    );
  }
}
