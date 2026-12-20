import 'package:flutter/material.dart';
import 'package:my_web_app/services/asset_legacy_migration_preview.dart';

/// Displays an owner-unknown legacy migration preview (#6851).
///
/// The user sees exactly which keys would be migrated, which keys exist
/// only on this device, and which keys conflict (both values preserved)
/// before confirming. Confirm is disabled when applying is blocked
/// (logged out, or the server snapshot could not be verified offline).
class AssetLegacyMigrationPreviewCard extends StatelessWidget {
  const AssetLegacyMigrationPreviewCard({
    super.key,
    required this.preview,
    this.onConfirm,
    this.onCancel,
  });

  final AssetLegacyMigrationPreview preview;
  final VoidCallback? onConfirm;
  final VoidCallback? onCancel;

  static String classificationLabel(
    AssetLegacyMigrationClassification classification,
  ) {
    switch (classification) {
      case AssetLegacyMigrationClassification.localOnly:
        return 'この端末のみ';
      case AssetLegacyMigrationClassification.serverOnly:
        return 'サーバのみ';
      case AssetLegacyMigrationClassification.identical:
        return '同一';
      case AssetLegacyMigrationClassification.conflict:
        return '競合（両方を保存）';
      case AssetLegacyMigrationClassification.empty:
        return '空';
    }
  }

  @override
  Widget build(BuildContext context) {
    final blockedReason = preview.blockedReason;
    return Card(
      key: const ValueKey<String>('asset_legacy_migration_preview_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'legacyデータ移行プレビュー',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (preview.ownerUnknown)
              const Text('所有者が記録されていない端末内データです。内容を確認するまでアップロードしません。'),
            Text(
              '対象 ${preview.items.length}件 / この端末のみ '
              '${preview.localOnlyItems.length}件 / 競合 '
              '${preview.conflictItems.length}件',
            ),
            const SizedBox(height: 8),
            for (final item in preview.items)
              ListTile(
                key: ValueKey<String>(
                  'asset_legacy_migration_item_${item.prefKey}',
                ),
                dense: true,
                title: Text(item.prefKey),
                subtitle: Text(item.summary),
                trailing: Text(classificationLabel(item.classification)),
              ),
            if (preview.hasConflicts)
              const Text('競合したデータは、ローカルとサーバの両方を保存してから移行します。'),
            if (blockedReason != null) ...[
              const SizedBox(height: 8),
              Text(blockedReason, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const ValueKey<String>('asset_legacy_migration_cancel'),
                  onPressed: onCancel,
                  child: const Text('キャンセル'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey<String>('asset_legacy_migration_confirm'),
                  onPressed: preview.canApply ? onConfirm : null,
                  child: const Text('確認して移行'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
