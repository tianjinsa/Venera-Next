import 'package:flutter/material.dart';
import 'package:venera_next/foundation/translations.dart';

import 'app_dialog.dart';
import 'mobile_ui.dart';

Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  if (!MobileUi.enabledOf(context)) {
    return showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
    );
  }
  return showAppDialog<DateTime>(
    context: context,
    builder: (_) => _DatePicker(
      initialDate: DateUtils.dateOnly(initialDate),
      firstDate: DateUtils.dateOnly(firstDate),
      lastDate: DateUtils.dateOnly(lastDate),
    ),
  );
}

class _DatePicker extends StatefulWidget {
  const _DatePicker({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
  });

  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;

  @override
  State<_DatePicker> createState() => _DatePickerState();
}

class _DatePickerState extends State<_DatePicker> {
  late var _date = widget.initialDate;
  final _form = GlobalKey<FormState>();
  bool _usingKeyboard = false;

  void _confirm() {
    if (_usingKeyboard) {
      final form = _form.currentState!;
      if (!form.validate()) return;
      form.save();
    }
    Navigator.of(context).pop(_date);
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final toggleLabel = _usingKeyboard
        ? localizations.calendarModeButtonLabel
        : localizations.inputDateModeButtonLabel;
    return AppAlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(localizations.datePickerHelpText)),
          MobileToolbarButton(
            label: toggleLabel,
            icon: Icon(
              _usingKeyboard ? Icons.calendar_today : Icons.edit_outlined,
            ),
            onPressed: () {
              if (_usingKeyboard) _form.currentState?.save();
              setState(() => _usingKeyboard = !_usingKeyboard);
            },
          ),
        ],
      ),
      content: SizedBox(
        width: 340,
        child: _usingKeyboard
            ? Form(
                key: _form,
                child: InputDatePickerFormField(
                  autofocus: true,
                  initialDate: _date,
                  firstDate: widget.firstDate,
                  lastDate: widget.lastDate,
                  onDateSaved: (value) => _date = value,
                  onDateSubmitted: (_) => _confirm(),
                ),
              )
            : MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.6,
                child: SizedBox(
                  height: 350,
                  child: CalendarDatePicker(
                    initialDate: _date,
                    firstDate: widget.firstDate,
                    lastDate: widget.lastDate,
                    onDateChanged: (value) => _date = value,
                  ),
                ),
              ),
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel'.tl),
        ),
        AppDialogAction(
          primary: true,
          onPressed: _confirm,
          child: Text(localizations.okButtonLabel),
        ),
      ],
    );
  }
}
