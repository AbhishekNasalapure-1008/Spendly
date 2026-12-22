// FACULTY EXPLANATION:
// "I use the saved expense ID to show a purchase, edit it or attach proof of payment."
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import 'ledger.dart';
import 'layout.dart';
import 'expense_form.dart';

// Pick a JPEG or PNG, check size and decoding, and return bytes or null on cancellation.
Future<Uint8List?> pickReceipt() async {
  const images = XTypeGroup(
      label: 'Receipt images',
      extensions: ['png', 'jpg', 'jpeg'],
      mimeTypes: ['image/png', 'image/jpeg']);
  final file = await openFile(acceptedTypeGroups: [images]);
  if (file == null) return null;
  if (await file.length() > 5 * 1024 * 1024) {
    throw const FormatException('Choose a receipt under 5 MB.');
  }
  final bytes = await file.readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 100);
  try {
    (await codec.getNextFrame()).image.dispose();
  } finally {
    codec.dispose();
  }
  return bytes;
}

// The route supplies an expense ID and whether editing was requested.
class ExpensePage extends ConsumerWidget {
  const ExpensePage(this.id, {super.key, this.edit = false});
  final int? id;
  final bool edit;
  // Load the row through Riverpod and choose the details view or the prefilled form.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const appBar = SpendlyAppBar(backFallback: '/activity');
    final missing = Scaffold(
        appBar: appBar,
        body: Center(
            child: TextButton(
                onPressed: () => context.go('/activity'),
                child: const Text('Expense unavailable. View transactions'))));
    if (id == null) return missing;
    return ref.watch(expenseProvider(id!)).when(
        loading: () => const Scaffold(
            appBar: appBar, body: Center(child: CircularProgressIndicator())),
        error: (_, __) =>
            Scaffold(appBar: appBar, body: Retry(() => ref.invalidate(expenseProvider(id!)))),
        data: (row) {
          if (row == null) return missing;
          return edit ? ExpenseForm(original: row) : Details(row);
        });
  }
}

// Show the fields and actions for a single loaded transaction.
class Details extends ConsumerWidget {
  const Details(this.row, {super.key});
  final RowData row;
  // Extract the SQLite key used by receipt, edit and delete actions.
  int get id => row['id'] as int;
  // Ask for an image and save the selected bytes through the local ledger.
  Future<void> attach(BuildContext context, WidgetRef ref) async {
    try {
      final bytes = await pickReceipt();
      if (bytes == null) return;
      if (!context.mounted) return;
      await (await ref.read(ledgerProvider.future)).attach(id, bytes);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e is FormatException
                ? e.message
                : 'Could not attach receipt. Choose a PNG or JPEG image.')));
      }
    }
  }

  // Ask for confirmation before deleting this expense and leaving its detail screen.
  Future<void> remove(BuildContext context, WidgetRef ref) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
                title: const Text('Delete expense?'),
                content: Text(
                    'Remove “${row['title']}” and its receipt from your records?'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('Delete'))
                ]));
    if (yes != true || !context.mounted) return;
    try {
      await (await ref.read(ledgerProvider.future)).delete(id);
      if (context.mounted) context.go('/activity');
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not delete expense. Please retry.')));
      }
    }
  }

  // Display the transaction, any saved receipt and the available actions.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = row['image'] as Uint8List?;
    return PageBody([
      const Heading('Transaction details', 'Review and manage an expense.'),
      InfoCard('− ${rupees(row['amount'] as int)}',
          '${row['title']} · ${row['category']}',
          dark: true),
      for (final item in [
        (
          'Date',
          MaterialLocalizations.of(context).formatFullDate(expenseDate(row))
        ),
        ('Payment method', row['payment'] as String),
        (
          'Notes',
          (row['notes'] as String).isEmpty ? 'No notes' : row['notes'] as String
        )
      ]) ...[
        Text(item.$1, style: const TextStyle(color: muted)),
        const SizedBox(height: 4),
        InputDecorator(
            decoration: const InputDecoration(), child: Text(item.$2)),
        const SizedBox(height: 12)
      ],
      if (image != null)
        Image.memory(image,
            height: 180,
            fit: BoxFit.contain,
            semanticLabel: 'Attached receipt'),
      Card(
          elevation: 0,
          color: Colors.white,
          margin: EdgeInsets.zero,
          child: ListTile(
              title: const Text('Receipt'),
              subtitle:
                  Text(image == null ? 'Attach receipt' : 'Replace receipt'),
              onTap: () => attach(context, ref))),
      const SizedBox(height: 12),
      FilledButton(
          onPressed: () => context.push('/expenses/$id/edit'),
          child: const Text('Edit expense')),
      TextButton(
          onPressed: () => remove(context, ref),
          child: const Text('Delete expense'))
    ],
          appBar: const SpendlyAppBar(backFallback: '/activity'),
          footer: const FinanceNav(1));
  }
}
