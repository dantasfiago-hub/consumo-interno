import 'package:flutter/material.dart';

Future<bool> confirmUnauthenticatedBackup(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Backup não autenticado'),
        content: const Text(
          'Este backup é de um formato antigo ou não possui envelope. A integridade pode ser verificada, mas não é possível provar quem o criou. Restaure somente se você confiar na origem. A confirmação será registrada na auditoria local.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar restauração'),
          ),
        ],
      ),
    ) ??
    false;
