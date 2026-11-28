import 'package:asciidoc_editor/controllers/document_controller.dart';
import 'package:asciidoc_editor/main.dart';
import 'package:asciidoc_editor/services/settings_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'document_controller_test.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Widget buildApp({
    required Size size,
    required DocumentController controller,
    required SettingsService settings,
  }) {
    return MediaQuery(
      data: MediaQueryData(size: size),
      child: AsciiDocEditorApp(
        documentController: controller,
        settingsService: settings,
      ),
    );
  }

  testWidgets(
      'Googlebook (1280x800) shows editor left, preview right, no Preview button, and auto-expands docked sidebar with 2+ docs',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final service = FakePlatformDocumentService();
    final controller = DocumentController(platformService: service);
    final settings = SettingsService();
    addTearDown(() {
      controller.dispose();
      service.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      buildApp(size: const Size(1280, 800), controller: controller, settings: settings),
    );

    final editorFinder = find.byKey(
      ValueKey<String>('asciidoc_editor_field_${controller.activeDocumentId}'),
    );
    final previewFinder = find.byKey(const ValueKey<String>('asciidoc_preview_pane'));
    final previewButtonFinder = find.byKey(const ValueKey<String>('preview_toggle_button'));
    final dockedSidebarFinder =
        find.byKey(const ValueKey<String>('docked_documents_sidebar'));

    expect(editorFinder, findsOneWidget);
    expect(previewFinder, findsOneWidget);
    expect(previewButtonFinder, findsNothing);
    // Collapsed by default with 1 document.
    expect(dockedSidebarFinder, findsNothing);

    final editorRect = tester.getRect(editorFinder);
    final previewRect = tester.getRect(previewFinder);
    expect(editorRect.left, lessThan(previewRect.left));

    // Adding a second document auto-expands the docked sidebar.
    controller.newDocument();
    await tester.pump();
    expect(dockedSidebarFinder, findsOneWidget);
    expect(find.text('Untitled.adoc'), findsOneWidget);
    expect(find.text('Untitled 2.adoc'), findsWidgets);

    // Toggling the sidebar button collapses it.
    await tester.tap(find.byKey(const ValueKey<String>('documents_drawer_button')));
    await tester.pump();
    expect(dockedSidebarFinder, findsNothing);
  });

  testWidgets(
      'Phone (412x915) shows Preview button, opens modal drawer, and switches documents',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final service = FakePlatformDocumentService();
    final controller = DocumentController(platformService: service);
    final settings = SettingsService();
    addTearDown(() {
      controller.dispose();
      service.dispose();
      settings.dispose();
    });

    controller.newDocument();
    await tester.pumpWidget(
      buildApp(size: const Size(412, 915), controller: controller, settings: settings),
    );

    final previewButtonFinder = find.byKey(const ValueKey<String>('preview_toggle_button'));
    expect(previewButtonFinder, findsOneWidget);
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);

    // Open modal drawer and switch to the first document.
    await tester.tap(find.byKey(const ValueKey<String>('documents_drawer_button')));
    await tester.pumpAndSettle();

    final firstDocId = controller.documents.first.id;
    await tester.tap(find.byKey(ValueKey<String>('drawer_doc_$firstDocId')));
    await tester.pumpAndSettle();

    expect(controller.activeDocumentId, firstDocId);

    // Toggle preview button.
    await tester.tap(previewButtonFinder);
    await tester.pump();
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
  });

  testWidgets('Closing an unsaved untitled document shows Save/Discard/Cancel dialog',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final service = FakePlatformDocumentService();
    final controller = DocumentController(platformService: service);
    final settings = SettingsService();
    addTearDown(() {
      controller.dispose();
      service.dispose();
      settings.dispose();
    });

    controller.textController.text = '= Unsaved draft';
    controller.newDocument();
    await tester.pumpWidget(
      buildApp(size: const Size(1280, 800), controller: controller, settings: settings),
    );

    final unsavedId = controller.documents.first.id;
    await tester.tap(find.byKey(ValueKey<String>('close_doc_$unsavedId')));
    await tester.pumpAndSettle();

    expect(find.text('Unsaved changes'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(controller.documents.length, 1);
  });

  testWidgets('Switching documents restores editor focus and preserves cursor position',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final service = FakePlatformDocumentService();
    final controller = DocumentController(platformService: service);
    final settings = SettingsService();
    addTearDown(() {
      controller.dispose();
      service.dispose();
      settings.dispose();
    });

    final firstId = controller.activeDocumentId;
    controller.textController.text =
        List<String>.generate(80, (i) => 'Doc A line ${i + 1}').join('\n');
    controller.textController.selection = const TextSelection.collapsed(offset: 9);

    controller.newDocument();
    final secondId = controller.activeDocumentId;
    controller.textController.text =
        List<String>.generate(80, (i) => 'Doc B line ${i + 1}').join('\n');
    controller.textController.selection = const TextSelection.collapsed(offset: 16);

    await tester.pumpWidget(
      buildApp(size: const Size(1280, 800), controller: controller, settings: settings),
    );
    await tester.pump();

    // Scroll Doc B down before switching away.
    controller.scrollController.jumpTo(240);
    await tester.pump();
    expect(controller.scrollController.offset, 240);

    // Switch back to first document via sidebar tap.
    await tester.tap(find.byKey(ValueKey<String>('drawer_doc_$firstId')));
    await tester.pump();

    expect(controller.activeDocumentId, firstId);
    expect(controller.focusNode.hasFocus, isTrue);
    expect(controller.textController.selection.baseOffset, 9);

    // Scroll Doc A to a different position.
    controller.scrollController.jumpTo(120);
    await tester.pump();

    // Switch to second document via keyboard cycle.
    controller.selectNextDocument();
    await tester.pump();

    expect(controller.activeDocumentId, secondId);
    expect(controller.focusNode.hasFocus, isTrue);
    expect(controller.textController.selection.baseOffset, 16);
    expect(controller.scrollController.offset, 240);

    // Switch back to first document and verify its scroll offset is still 120.
    controller.selectPreviousDocument();
    await tester.pump();
    expect(controller.activeDocumentId, firstId);
    expect(controller.focusNode.hasFocus, isTrue);
    expect(controller.scrollController.offset, 120);
  });

  testWidgets('Newly opened documents always start at line 1 (offset 0, scroll 0)',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final service = FakePlatformDocumentService();
    service.files['content://docs/first.adoc'] =
        List<String>.generate(80, (i) => 'First line ${i + 1}').join('\n');
    service.files['content://docs/second.adoc'] =
        List<String>.generate(80, (i) => 'Second line ${i + 1}').join('\n');

    final controller = DocumentController(platformService: service);
    final settings = SettingsService();
    addTearDown(() {
      controller.dispose();
      service.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      buildApp(size: const Size(1280, 800), controller: controller, settings: settings),
    );
    await controller.openFromUri('content://docs/first.adoc');
    await tester.pump();

    // Move cursor to line 10 and scroll down in the first document.
    expect(controller.textController.selection.baseOffset, 0);
    controller.textController.selection = const TextSelection.collapsed(offset: 130);
    controller.scrollController.jumpTo(200);
    await tester.pump();

    // Open a second document and verify it starts at line 1 (offset 0, scroll 0).
    await controller.openFromUri('content://docs/second.adoc');
    await tester.pump();

    expect(controller.state.displayName, 'second.adoc');
    expect(controller.textController.selection.baseOffset, 0);
    expect(controller.scrollController.offset, 0.0);
  });

  testWidgets('Dark mode persists via SettingsService', (tester) async {
    final settings = SettingsService();
    addTearDown(settings.dispose);

    await settings.load();
    expect(settings.themeMode, ThemeMode.system);

    await settings.setThemeMode(ThemeMode.dark);
    expect(settings.themeMode, ThemeMode.dark);

    final reloaded = SettingsService();
    addTearDown(reloaded.dispose);
    await reloaded.load();
    expect(reloaded.themeMode, ThemeMode.dark);
  });
}
