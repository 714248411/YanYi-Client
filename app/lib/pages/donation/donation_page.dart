import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';

Future<void> showDonationQr(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(t.settingsTab.other.donate),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 435, maxHeight: 381),
        child: Image.asset('assets/img/donation_qr.png', fit: BoxFit.contain),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(MaterialLocalizations.of(dialogContext).closeButtonLabel),
        ),
      ],
    ),
  );
}
