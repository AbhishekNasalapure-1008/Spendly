// FACULTY EXPLANATION:
// "I reuse one form for adding a purchase and editing a saved expense."
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import 'ledger.dart';
import 'layout.dart';

// An optional original row supplies the starting values for an edit.
class ExpenseForm extends ConsumerStatefulWidget {
  const ExpenseForm({super.key, this.original});
  final RowData? original;
  // Create a separate form State for this expense.
  @override
  ConsumerState<ExpenseForm> createState() => _ExpenseFormState();
}

// Keep the draft and save flag while the user changes fields.
class _ExpenseFormState extends ConsumerState<ExpenseForm> {
  final form = GlobalKey<FormState>();
  late final row = widget.original;
  late String title = row?['title'] as String? ?? '',
      amount = row == null ? '' : decimalAmount(row!['amount'] as int),
      notes = row?['notes'] as String? ?? '';
  late String category = row?['category'] as String? ?? 'Food',
      payment = row?['payment'] as String? ?? 'UPI';
  late DateTime date = row == null ? DateTime.now() : expenseDate(row!);
  bool busy = false;
  // Validate the fields, convert the amount to paise and pass the row and optional ID to
  // Ledger.save.
  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final ledger = await ref.read(ledgerProvider.future);
      await ledger.save({
        'title': title.trim(),
        'amount': parsePaise(amount)!,
        'category': category,
        'occurred': date.millisecondsSinceEpoch,
        'payment': payment,
        'notes': notes.trim()
      }, id: row?['id'] as int?);
      if (mounted) backTo(context, '/activity');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not save expense. Please retry.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // Build the inputs and choices. setState redraws the form after a local selection
  // changes.
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: const SpendlyAppBar(backFallback: '/activity'),
      body: SafeArea(
          top: false,
          child: Form(
              key: form,
              child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Heading(row == null ? 'Add expense' : 'Edit expense',
                            'Record a purchase in seconds'),
                        const Text('Amount'),
                        TextFormField(
                            initialValue: amount,
                            style: const TextStyle(
                                fontSize: 32, fontWeight: FontWeight.w600),
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                prefixText: '₹  ',
                                hintText: '0.00',
                                filled: false,
                                border: UnderlineInputBorder()),
                            onChanged: (v) => amount = v,
                            validator: (v) => (parsePaise(v ?? '') ?? 0) <= 0
                                ? 'Enter a positive amount with up to two decimal places'
                                : null),
                        const SizedBox(height: 20),
                        const Text('Expense title'),
                        TextFormField(
                            initialValue: title,
                            decoration: const InputDecoration(
                                hintText: 'e.g. Lunch, bus pass, books'),
                            onChanged: (v) => title = v,
                            validator: (v) => v == null || v.trim().isEmpty
                                ? 'Enter an expense title'
                                : null),
                        const SizedBox(height: 20),
                        const Text('Category'),
                        const SizedBox(height: 8),
                        LayoutBuilder(
                            builder: (context, box) =>
                                Wrap(spacing: 8, runSpacing: 8, children: [
                                  for (final entry in categories.entries)
                                    SizedBox(
                                        width: (box.maxWidth - 16) / 3,
                                        height: 62,
                                        child: OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                                foregroundColor: ink,
                                                textStyle: const TextStyle(
                                                    fontSize: 12),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 16),
                                                backgroundColor: entry.key ==
                                                        category
                                                    ? const Color(0xffe5f3ec)
                                                    : Colors.white,
                                                side: BorderSide(
                                                    color: entry.key == category
                                                        ? green
                                                        : const Color(
                                                            0xffdce5df)),
                                                shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            12))),
                                            onPressed: () => setState(
                                                () => category = entry.key),
                                            child:
                                                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                              Icon(entry.value,
                                                  size: 17, color: green),
                                              const SizedBox(width: 6),
                                              Flexible(child: Text(entry.key)),
                                            ])))
                                ])),
                        const SizedBox(height: 20),
                        Row(children: [
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                const Text('Date'),
                                TextButton(
                                    style: TextButton.styleFrom(
                                        minimumSize: const Size.fromHeight(48),
                                        backgroundColor: Colors.white,
                                        foregroundColor: ink,
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12))),
                                    onPressed: () async {
                                      final picked = await showDatePicker(
                                          context: context,
                                          initialDate: date,
                                          firstDate: DateTime(1900),
                                          lastDate: DateTime(2200));
                                      if (picked != null && mounted) {
                                        setState(() => date = picked);
                                      }
                                    },
                                    child: Text(
                                        MaterialLocalizations.of(context)
                                            .formatMediumDate(date)))
                              ])),
                          const SizedBox(width: 12),
                          Expanded(
                              child: DropdownButtonFormField(
                                  value: payment,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                      labelText: 'Payment method'),
                                  items: [
                                    for (final p in payments)
                                      DropdownMenuItem(value: p, child: Text(p))
                                  ],
                                  onChanged: (v) =>
                                      setState(() => payment = v!)))
                        ]),
                        const SizedBox(height: 20),
                        const Text('Note (optional)'),
                        TextFormField(
                            initialValue: notes,
                            maxLines: 2,
                            decoration:
                                const InputDecoration(hintText: 'Add a note…'),
                            onChanged: (v) => notes = v),
                        const SizedBox(height: 24),
                        FilledButton(
                            onPressed: busy ? null : save,
                            child: Text(
                                row == null ? 'Save expense' : 'Save changes'))
                      ])))));
}
