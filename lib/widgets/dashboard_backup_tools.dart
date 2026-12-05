import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../services/ad_service.dart';
import '../services/database_service.dart';
import '../utils/file_storage_helper.dart';
import '../utils/sql_csv_utils.dart';

/// Action bar & dialogs for DashboardScreen:
/// - Dump: SQL dump (schema + data)
/// - Export: CSV data export
/// - Restore: Execute SQL script file
/// - Import: Import CSV rows into a table
class DashboardBackupBar extends StatelessWidget {
  final String? databaseName;
  final List<String> tableNames;
  final VoidCallback onCompleted;

  const DashboardBackupBar({
    super.key,
    required this.databaseName,
    required this.tableNames,
    required this.onCompleted,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        border: Border(
          top: BorderSide(color: Theme.of(context).dividerColor, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          _buildBtn(
            context,
            icon: Icons.archive_outlined,
            label: 'Dump',
            onPressed: tableNames.isEmpty ? null : () => _handleDump(context),
          ),
          const SizedBox(width: 6),
          _buildBtn(
            context,
            icon: Icons.upload_file_outlined,
            label: 'Export',
            onPressed: tableNames.isEmpty ? null : () => _handleExport(context),
          ),
          const SizedBox(width: 6),
          _buildBtn(
            context,
            icon: Icons.restore_page_outlined,
            label: 'Restore',
            onPressed: () => _handleRestore(context),
          ),
          const SizedBox(width: 6),
          _buildBtn(
            context,
            icon: Icons.download_for_offline_outlined,
            label: 'Import',
            onPressed: tableNames.isEmpty ? null : () => _handleImport(context),
          ),
        ],
      ),
    );
  }

  Widget _buildBtn(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return Expanded(
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 16),
        label: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }

  Future<void> _handleDump(BuildContext context) async {
    final dbLabel = (databaseName?.isNotEmpty == true) ? databaseName! : 'db';
    final defaultFile = '${dbLabel}_dump_${FileStorageHelper.timestamp()}.sql';
    final result = await showDialog<_MultiTableFileChoice>(
      context: context,
      builder: (_) => _MultiTableFileDialog(
        title: 'SQL Dump',
        allTables: tableNames,
        defaultFileName: defaultFile,
        fileLabel: 'SQL File Name',
      ),
    );
    if (result == null || result.tables.isEmpty || !context.mounted) return;

    final allowed = await AdService.handleDumpAdGate(context);
    if (!allowed || !context.mounted) return;

    final progress = ValueNotifier<String>('Preparing SQL dump...');
    _showProgressDialog(context, progress);

    try {
      final dir = await FileStorageHelper.getBackupDirectory();
      var name = result.fileName.trim();
      if (!name.toLowerCase().endsWith('.sql')) name = '$name.sql';
      final file = File(p.join(dir.path, name));

      final sql = await DatabaseService().dumpTables(
        result.tables,
        onProgress: (done, total, table) {
          progress.value = table.isEmpty
              ? 'Writing file...'
              : 'Dumping ($done/$total): $table';
        },
      );
      await file.writeAsString(sql, flush: true);

      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _showResultSnackBar(context, 'SQL Dump saved: ${file.path}');
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _showErrorDialog(context, 'SQL Dump Failed', '$e');
      }
    } finally {
      progress.dispose();
    }
  }

  Future<void> _handleExport(BuildContext context) async {
    final selectedTable = await _pickSingleTable(
      context,
      title: 'Export Table to CSV',
    );
    if (selectedTable == null || !context.mounted) return;

    final defaultName =
        '${selectedTable}_${FileStorageHelper.timestamp()}.csv';
    final fileName = await _promptFileName(
      context,
      title: 'Export CSV ($selectedTable)',
      defaultName: defaultName,
    );
    if (fileName == null || fileName.trim().isEmpty || !context.mounted) return;

    final allowed = await AdService.handleExportAdGate(context);
    if (!allowed || !context.mounted) return;

    final progress = ValueNotifier<String>('Exporting $selectedTable to CSV...');
    _showProgressDialog(context, progress);

    try {
      final dir = await FileStorageHelper.getBackupDirectory();
      var name = fileName.trim();
      if (!name.toLowerCase().endsWith('.csv')) name = '$name.csv';
      final file = File(p.join(dir.path, name));

      final csv = await DatabaseService().exportTableToCsv(selectedTable);
      await file.writeAsString(csv, flush: true);

      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _showResultSnackBar(context, 'CSV exported: ${file.path}');
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _showErrorDialog(context, 'CSV Export Failed', '$e');
      }
    } finally {
      progress.dispose();
    }
  }

  Future<void> _handleRestore(BuildContext context) async {
    final file = await _pickBackupFile(
      context,
      title: 'Restore SQL File',
      extensions: const ['.sql'],
    );
    if (file == null || !context.mounted) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm SQL Restore'),
        content: Text(
          'Execute SQL statements from:\n${p.basename(file.path)}\n\n'
          'Existing tables in "${databaseName ?? ''}" may be overwritten if the dump contains DROP/CREATE statements.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirm != true || !context.mounted) return;

    final allowed = await AdService.handleRestoreAdGate(context);
    if (!allowed || !context.mounted) return;

    final progress = ValueNotifier<String>('Reading SQL file...');
    _showProgressDialog(context, progress);

    try {
      final content = await file.readAsString();
      final statements = SqlScriptSplitter.split(content);
      if (statements.isEmpty) {
        throw Exception('No executable SQL statements found in file.');
      }

      final errors = <String>[];
      final executed = await DatabaseService().executeStatements(
        statements,
        stopOnError: false,
        errors: errors,
        onProgress: (done, total) {
          progress.value = 'Executing SQL ($done / $total)...';
        },
      );

      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        onCompleted();
        if (errors.isEmpty) {
          _showResultSnackBar(
            context,
            'Restore completed ($executed statements executed).',
          );
        } else {
          _showErrorDialog(
            context,
            'Restore Completed with Warnings',
            'Executed: $executed / ${statements.length}\nFailed: ${errors.length}\n\n${errors.take(5).join('\n\n')}',
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _showErrorDialog(context, 'SQL Restore Failed', '$e');
      }
    } finally {
      progress.dispose();
    }
  }

  Future<void> _handleImport(BuildContext context) async {
    final targetTable = await _pickSingleTable(
      context,
      title: 'Select Target Table for CSV Import',
    );
    if (targetTable == null || !context.mounted) return;

    final file = await _pickBackupFile(
      context,
      title: 'Select CSV File ($targetTable)',
      extensions: const ['.csv'],
    );
    if (file == null || !context.mounted) return;

    final allowed = await AdService.handleImportAdGate(context);
    if (!allowed || !context.mounted) return;

    final progress = ValueNotifier<String>('Parsing CSV file...');
    _showProgressDialog(context, progress);

    try {
      final raw = await file.readAsString();
      final parsed = CsvUtils.parse(raw);
      if (parsed.length < 2) {
        throw Exception(
          'CSV file must include a header row and at least one data row.',
        );
      }

      final columns = parsed.first.map((f) => f.value.trim()).toList();
      final dataRows = parsed.skip(1).map((row) {
        return row
            .map<String?>((f) => (!f.quoted && f.value.isEmpty) ? null : f.value)
            .toList();
      }).toList();

      final errors = <String>[];
      final inserted = await DatabaseService().importRows(
        targetTable,
        columns,
        dataRows,
        errors: errors,
        onProgress: (done, total) {
          progress.value = 'Importing into $targetTable ($done / $total)...';
        },
      );

      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        onCompleted();
        if (errors.isEmpty) {
          _showResultSnackBar(
            context,
            'Imported $inserted rows into $targetTable.',
          );
        } else {
          _showErrorDialog(
            context,
            'CSV Import Completed with Warnings',
            'Inserted: $inserted / ${dataRows.length}\nFailed: ${errors.length}\n\n${errors.take(5).join('\n')}',
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _showErrorDialog(context, 'CSV Import Failed', '$e');
      }
    } finally {
      progress.dispose();
    }
  }

  Future<String?> _pickSingleTable(
    BuildContext context, {
    required String title,
  }) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 340,
          height: 320,
          child: ListView.separated(
            itemCount: tableNames.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, index) {
              final t = tableNames[index];
              return ListTile(
                dense: true,
                leading: const Icon(Icons.table_rows_outlined, size: 18),
                title: Text(t, style: const TextStyle(fontSize: 13)),
                onTap: () => Navigator.pop(ctx, t),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<String?> _promptFileName(
    BuildContext context, {
    required String title,
    required String defaultName,
  }) {
    final controller = TextEditingController(text: defaultName);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'File Name (saved in Download/MyDB)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<File?> _pickBackupFile(
    BuildContext context, {
    required String title,
    required List<String> extensions,
  }) async {
    final files = await FileStorageHelper.listBackupFiles(extensions);
    final backupDir = await FileStorageHelper.getBackupDirectory();
    if (!context.mounted) return null;

    final pathController = TextEditingController();
    return showDialog<File>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Folder: ${backupDir.path}',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              if (files.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'No ${extensions.join('/')} files found in Download/MyDB or Download.\nEnter full file path below:',
                    style: const TextStyle(fontSize: 12),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: files.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final f = files[i];
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.insert_drive_file_outlined, size: 18),
                        title: Text(
                          p.basename(f.path),
                          style: const TextStyle(fontSize: 13),
                        ),
                        subtitle: Text(
                          p.dirname(f.path),
                          style: const TextStyle(fontSize: 10),
                        ),
                        onTap: () => Navigator.pop(ctx, f),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: pathController,
                style: const TextStyle(fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'Or enter file path (${extensions.join(', ')})',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final typed = pathController.text.trim();
              if (typed.isEmpty) return;
              final f = File(typed);
              if (!f.existsSync()) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('File not found: $typed')),
                );
                return;
              }
              Navigator.pop(ctx, f);
            },
            child: const Text('Use Path'),
          ),
        ],
      ),
    );
  }

  void _showProgressDialog(BuildContext context, ValueNotifier<String> text) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 16),
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: text,
                  builder: (_, val, _) =>
                      Text(val, style: const TextStyle(fontSize: 13)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showResultSnackBar(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
    );
  }

  void _showErrorDialog(BuildContext context, String title, String message) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Text(message, style: const TextStyle(fontSize: 12)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}

class _MultiTableFileChoice {
  final List<String> tables;
  final String fileName;
  const _MultiTableFileChoice(this.tables, this.fileName);
}

class _MultiTableFileDialog extends StatefulWidget {
  final String title;
  final List<String> allTables;
  final String defaultFileName;
  final String fileLabel;

  const _MultiTableFileDialog({
    required this.title,
    required this.allTables,
    required this.defaultFileName,
    required this.fileLabel,
  });

  @override
  State<_MultiTableFileDialog> createState() => _MultiTableFileDialogState();
}

class _MultiTableFileDialogState extends State<_MultiTableFileDialog> {
  late final Set<String> _selected = Set<String>.from(widget.allTables);
  late final TextEditingController _fileCtrl = TextEditingController(
    text: widget.defaultFileName,
  );

  @override
  void dispose() {
    _fileCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allChecked = _selected.length == widget.allTables.length;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 350,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _fileCtrl,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                labelText: '${widget.fileLabel} (Download/MyDB)',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Select All (${_selected.length}/${widget.allTables.length})',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              value: allChecked,
              onChanged: (v) {
                setState(() {
                  if (v == true) {
                    _selected.addAll(widget.allTables);
                  } else {
                    _selected.clear();
                  }
                });
              },
            ),
            const Divider(height: 1),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.allTables.length,
                itemBuilder: (_, index) {
                  final t = widget.allTables[index];
                  return CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(t, style: const TextStyle(fontSize: 12)),
                    value: _selected.contains(t),
                    onChanged: (v) {
                      setState(() {
                        if (v == true) {
                          _selected.add(t);
                        } else {
                          _selected.remove(t);
                        }
                      });
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _selected.isEmpty || _fileCtrl.text.trim().isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  _MultiTableFileChoice(
                    widget.allTables.where(_selected.contains).toList(),
                    _fileCtrl.text.trim(),
                  ),
                ),
          child: const Text('Dump'),
        ),
      ],
    );
  }
}
