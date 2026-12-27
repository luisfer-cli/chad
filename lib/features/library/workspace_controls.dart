import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../services/database_store.dart';

class WorkspaceIcon extends StatelessWidget {
  const WorkspaceIcon(this.label, this.icon, this.onPressed, {this.order = 0, super.key});
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double order;

  @override
  Widget build(BuildContext context) => Semantics(button: true, sortKey: OrdinalSortKey(order),
    child: IconButton(tooltip: label, onPressed: onPressed,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: ExcludeSemantics(child: Icon(icon))));
}

class WorkspaceNotice extends StatelessWidget {
  const WorkspaceNotice(this.message, {this.action, super.key});
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true,
    child: Padding(padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 8),
      child: Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center,
        children: [Text(message), if (action case final widget?) widget])));
}

class WorkspaceNameDialog extends StatefulWidget {
  const WorkspaceNameDialog({required this.title, this.initial = '', super.key});
  final String title, initial;

  @override
  State<WorkspaceNameDialog> createState() => _WorkspaceNameDialogState();
}

class _WorkspaceNameDialogState extends State<WorkspaceNameDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() { _name.dispose(); super.dispose(); }

  void _submit() {
    if (_form.currentState?.validate() ?? false) Navigator.of(context).pop(_name.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(title: Text(widget.title), scrollable: true,
    content: Form(key: _form, autovalidateMode: AutovalidateMode.onUserInteraction,
      child: TextFormField(controller: _name, autofocus: true,
        decoration: const InputDecoration(labelText: 'Nombre'), textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.sentences, maxLength: 100,
        validator: (value) => value == null || value.trim().isEmpty ? 'Escribe un nombre.' : null,
        onFieldSubmitted: (_) => _submit())),
    actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
      FilledButton(onPressed: _submit, child: const Text('Guardar'))]);
}

class WorkspaceDestinationDialog extends StatelessWidget {
  const WorkspaceDestinationDialog({required this.title, required this.databases,
    this.emptyMessage = 'Primero crea o importa otra base en la biblioteca.', super.key});
  final String title, emptyMessage;
  final List<RecentDatabase> databases;

  @override
  Widget build(BuildContext context) => AlertDialog(title: Text(title),
    content: SizedBox(width: 400, child: databases.isEmpty
      ? Text(emptyMessage)
      : ListView.builder(shrinkWrap: true, itemCount: databases.length, itemBuilder: (context, index) {
        final database = databases[index];
        return ListTile(minTileHeight: 48, title: Text(database.name),
          leading: const ExcludeSemantics(child: Icon(Icons.storage_outlined)),
          onTap: () => Navigator.of(context).pop(database));
      })),
    actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar'))]);
}

typedef WorkspaceSelection = ({String source, Set<int> ids});
