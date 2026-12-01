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

Future<bool> confirmMissingCloudBackupKey(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Backup cifrado indisponível'),
        content: const Text(
          'Este aparelho não possui a chave necessária para abrir o backup cifrado da nuvem. A ativação pode continuar sincronizando dados já enviados ao servidor, mas os dados existentes apenas no backup não serão restaurados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Pular backup e sincronizar'),
          ),
        ],
      ),
    ) ??
    false;
