import 'package:flutter/material.dart';
import '../../core/store.dart';
import '../personal/ledger.dart';
import 'loan_book.dart';

class PlanningForm extends StatefulWidget {
  const PlanningForm(
      {super.key,
      required this.title,
      required this.fields,
      required this.save});
  final String title;
  final List<Widget> fields;
  final Future<void> Function() save;
  @override
  State<PlanningForm> createState() => _PlanningFormState();
}

class _PlanningFormState extends State<PlanningForm> {
  final form = GlobalKey<FormState>();
  bool busy = false;
  String? error;
  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await widget.save();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => error =
            e is FormatException ? e.message : 'Could not save. Please retry.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: AlertDialog(
          title: Text(widget.title),
          content: SingleChildScrollView(
              child: Form(
                  key: form,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final field in widget.fields)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: field),
                    if (error != null)
                      Text(error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error))
                  ]))),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: busy ? null : submit, child: const Text('Save'))
          ]));
}

Widget moneyField(int? initial, ValueChanged<int> change) => TextFormField(
    initialValue: initial == null ? '' : decimalAmount(initial),
    decoration: const InputDecoration(labelText: 'Amount in rupees'),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    validator: (v) => (parsePaise(v ?? '') ?? 0) > 0
        ? null
        : 'Enter a positive amount, up to two decimal places.',
    onChanged: (v) => change(parsePaise(v) ?? 0));
Widget choice(String label, String value, List<String> options,
        ValueChanged<String> change) =>
    DropdownButtonFormField<String>(
        value: value,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final option in options)
            DropdownMenuItem(value: option, child: Text(option))
        ],
        onChanged: (v) {
          if (v != null) change(v);
        });
String displayDay(BuildContext context, int day) =>
    MaterialLocalizations.of(context).formatShortDate(fromDay(day));
Widget dayField(String label, int initial, ValueChanged<int> change) =>
    FormField<int>(
        initialValue: initial,
        builder: (field) => TextButton(
            onPressed: () async {
              final result = await showDatePicker(
                  context: field.context,
                  initialDate: fromDay(field.value!),
                  firstDate: DateTime(1900),
                  lastDate: DateTime(2200));
              if (result != null && field.mounted) {
                final day = dayKey(result);
                field.didChange(day);
                change(day);
              }
            },
            child:
                Text('$label · ${displayDay(field.context, field.value!)}')));
