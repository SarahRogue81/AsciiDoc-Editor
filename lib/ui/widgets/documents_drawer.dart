import 'package:material_ui/material_ui.dart';

import '../../models/document_state.dart';

class DocumentsDrawer extends StatelessWidget {
  const DocumentsDrawer({
    super.key,
    required this.documents,
    required this.activeDocumentId,
    required this.onSelect,
    required this.onClose,
    required this.onNew,
    required this.onOpen,
  });

  final List<DocumentState> documents;
  final String activeDocumentId;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onClose;
  final VoidCallback onNew;
  final VoidCallback onOpen;

  String _subtitleFor(DocumentState doc) {
    if (doc.isReadOnly) return 'Read-only';
    return switch (doc.saveStatus) {
      SaveStatus.idle => doc.hasBackingFile ? 'Saved' : 'New document',
      SaveStatus.unsaved => doc.hasBackingFile ? 'Unsaved…' : 'Unsaved draft',
      SaveStatus.saving => 'Saving…',
      SaveStatus.saved => 'Saved',
      SaveStatus.error => 'Save error',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Material(
      color: colorScheme.surfaceContainerLow,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Documents',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${documents.length}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Open (Ctrl+O)',
                    icon: const Icon(Icons.folder_open_outlined, size: 20),
                    visualDensity: VisualDensity.compact,
                    onPressed: onOpen,
                  ),
                  IconButton(
                    tooltip: 'New (Ctrl+N)',
                    icon: const Icon(Icons.note_add_outlined, size: 20),
                    visualDensity: VisualDensity.compact,
                    onPressed: onNew,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                itemCount: documents.length,
                itemBuilder: (context, index) {
                  final doc = documents[index];
                  final isActive = doc.id == activeDocumentId;

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Material(
                      color: isActive
                          ? colorScheme.secondaryContainer
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        key: ValueKey<String>('drawer_doc_${doc.id}'),
                        canRequestFocus: false,
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => onSelect(doc.id),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                          child: Row(
                            children: [
                              Icon(
                                Icons.description_outlined,
                                size: 18,
                                color: isActive
                                    ? colorScheme.onSecondaryContainer
                                    : colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            doc.displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                              fontWeight: isActive
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                              color: isActive
                                                  ? colorScheme
                                                      .onSecondaryContainer
                                                  : colorScheme.onSurface,
                                            ),
                                          ),
                                        ),
                                        if (doc.hasUnsavedChanges) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              color: colorScheme.primary,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    Text(
                                      _subtitleFor(doc),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: doc.saveStatus == SaveStatus.error
                                            ? colorScheme.error
                                            : (isActive
                                                ? colorScheme
                                                    .onSecondaryContainer
                                                    .withValues(alpha: 0.78)
                                                : colorScheme.onSurfaceVariant),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                key: ValueKey<String>('close_doc_${doc.id}'),
                                tooltip: 'Close ${doc.displayName}',
                                icon: Icon(
                                  Icons.close,
                                  size: 18,
                                  color: isActive
                                      ? colorScheme.onSecondaryContainer
                                      : colorScheme.onSurfaceVariant,
                                ),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => onClose(doc.id),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
