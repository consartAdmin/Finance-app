import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api_service.dart';
import 'boleto.dart';
import 'models.dart';
import 'scan_boleto_page.dart';
import 'ui.dart';

/// Nova conta a pagar a partir do boleto: lê o código de barras pela câmera,
/// preenche valor e vencimento, e grava a linha digitável junto (assim o ERP
/// baixa o título sozinho quando o boleto for pago pelo Asaas).
class NewPayablePage extends StatefulWidget {
  /// Abre a câmera assim que a tela aparece.
  final bool scanOnOpen;
  const NewPayablePage({super.key, this.scanOnOpen = true});

  @override
  State<NewPayablePage> createState() => _NewPayablePageState();
}

class _NewPayablePageState extends State<NewPayablePage> {
  final _api = ApiService.instance;
  final _form = GlobalKey<FormState>();

  final _valueCtrl = TextEditingController();
  final _docCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String _code = ''; // dígitos do boleto (44, 47 ou 48)
  Supplier? _supplier;
  DateTime? _due;
  DateTime _issue = DateTime.now();
  bool _dueFromBoleto = false;

  List<Option> _categories = const [];
  List<Option> _subcategories = const [];
  String? _categoryId;
  String? _subcategoryId;

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadCategories();
    if (widget.scanOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
    }
  }

  @override
  void dispose() {
    _valueCtrl.dispose();
    _docCtrl.dispose();
    _descCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final c = await _api.cashCategories();
      if (mounted) setState(() => _categories = c);
    } catch (_) {
      // categoria é opcional; segue sem a lista
    }
  }

  Future<void> _loadSubcategories(String? categoryId,
      {String? select}) async {
    setState(() {
      _subcategories = const [];
      _subcategoryId = null;
    });
    if (categoryId == null || categoryId.isEmpty) return;
    try {
      final s = await _api.cashSubcategories(categoryId);
      if (!mounted || _categoryId != categoryId) return;
      setState(() {
        _subcategories = s;
        _subcategoryId =
            select != null && s.any((o) => o.id == select) ? select : null;
      });
    } catch (_) {}
  }

  Future<void> _scan() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ScanBoletoPage()),
    );
    if (code == null || !mounted) return;
    final value = barcodeValue(code) ?? 0;
    final due = barcodeDueDate(code);
    setState(() {
      _code = code;
      if (value > 0) _valueCtrl.text = _moneyText(value);
      if (due != null) {
        _due = due;
        _dueFromBoleto = true;
      } else {
        _dueFromBoleto = false;
      }
    });
  }

  Future<void> _pickSupplier() async {
    final s = await Navigator.of(context).push<Supplier>(
      MaterialPageRoute(builder: (_) => const SupplierPickerPage()),
    );
    if (s == null || !mounted) return;
    setState(() => _supplier = s);
    // categoria padrão do cadastro do fornecedor
    if (s.categoryId.isNotEmpty && _categories.any((c) => c.id == s.categoryId)) {
      setState(() => _categoryId = s.categoryId);
      _loadSubcategories(s.categoryId, select: s.subcategoryId);
    }
  }

  Future<void> _pickDate({required bool due}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: (due ? _due : _issue) ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 10),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (due) {
        _due = picked;
        _dueFromBoleto = false;
      } else {
        _issue = picked;
      }
    });
  }

  static String _moneyText(double v) =>
      v.toStringAsFixed(2).replaceAll('.', ',');

  static double _parseMoney(String s) {
    final t = s.trim().replaceAll('R\$', '').replaceAll(' ', '');
    if (t.isEmpty) return 0;
    // "1.234,56" ou "1234,56" ou "1234.56"
    final norm = t.contains(',')
        ? t.replaceAll('.', '').replaceAll(',', '.')
        : t;
    return double.tryParse(norm) ?? 0;
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    if (_supplier == null) {
      showSnack(context, 'Escolha o fornecedor.', error: true);
      return;
    }
    if (_due == null) {
      showSnack(context, 'Informe o vencimento.', error: true);
      return;
    }
    final value = _parseMoney(_valueCtrl.text);
    final boletoValue = barcodeValue(_code) ?? 0;
    if (boletoValue > 0 && (boletoValue - value).abs() > 0.009) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Valor diferente do boleto'),
          content: Text('O boleto é de ${money(boletoValue)} e a conta '
              'ficará com ${money(value)}. Salvar assim mesmo?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Voltar')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Salvar')),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }

    setState(() => _saving = true);
    try {
      final body = <String, dynamic>{
        'supplier_id': _supplier!.id,
        'issue_date': isoDate(_issue),
        'due_date': isoDate(_due!),
        'total_value': value,
        'amount_paid': 0,
        'status': 'PENDING',
        if (_docCtrl.text.trim().isNotEmpty)
          'invoice_number': _docCtrl.text.trim(),
        if (_descCtrl.text.trim().isNotEmpty)
          'description': _descCtrl.text.trim(),
        if (_notesCtrl.text.trim().isNotEmpty) 'notes': _notesCtrl.text.trim(),
        if (_categoryId != null) 'category_id': int.tryParse(_categoryId!),
        if (_subcategoryId != null)
          'subcategory_id': int.tryParse(_subcategoryId!),
        if (_code.isNotEmpty) 'digitable_line': _code,
      };
      await _api.createPayable(body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_code.isEmpty
            ? 'Conta a pagar criada.'
            : 'Conta a pagar criada. Ela será baixada sozinha quando o '
                'boleto for pago pelo Asaas.'),
      ));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final boletoValue = barcodeValue(_code) ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Nova conta a pagar')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Icon(Icons.receipt_long_outlined),
                      const SizedBox(width: 8),
                      Text('Boleto', style: theme.textTheme.titleSmall),
                    ]),
                    const SizedBox(height: 8),
                    if (_code.isEmpty)
                      Text('Leia o código de barras para preencher o valor '
                          'e o vencimento.',
                          style: theme.textTheme.bodySmall)
                    else ...[
                      SelectableText(formatDigitableLine(_code),
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 13)),
                      if (boletoValue > 0) ...[
                        const SizedBox(height: 4),
                        Text('Valor no boleto: ${money(boletoValue)}',
                            style: theme.textTheme.bodySmall),
                      ],
                    ],
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: _saving ? null : _scan,
                          icon: const Icon(Icons.qr_code_scanner),
                          label: Text(_code.isEmpty
                              ? 'Ler código de barras'
                              : 'Ler de novo'),
                        ),
                      ),
                      if (_code.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Tirar o boleto',
                          onPressed: () => setState(() => _code = ''),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ]),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            _PickerField(
              label: 'Fornecedor *',
              value: _supplier == null
                  ? ''
                  : (_supplier!.tradeName.isNotEmpty &&
                          _supplier!.tradeName != _supplier!.name
                      ? '${_supplier!.name} (${_supplier!.tradeName})'
                      : _supplier!.name),
              hint: 'Toque para buscar',
              icon: Icons.storefront_outlined,
              onTap: _saving ? null : _pickSupplier,
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _valueCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Valor *',
                    prefixText: 'R\$ ',
                  ),
                  validator: (v) => _parseMoney(v ?? '') > 0
                      ? null
                      : 'Informe o valor',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _PickerField(
                  label: 'Vencimento *',
                  value: _due == null ? '' : formatDate(_due),
                  hint: 'Escolher',
                  icon: Icons.event,
                  helper: _dueFromBoleto ? 'Do boleto' : null,
                  onTap: _saving ? null : () => _pickDate(due: true),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _docCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Nota / documento'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _PickerField(
                  label: 'Emissão',
                  value: formatDate(_issue),
                  icon: Icons.event_note,
                  onTap: _saving ? null : () => _pickDate(due: false),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _descCtrl,
              decoration: const InputDecoration(labelText: 'Descrição'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: ValueKey('cat-$_categoryId-${_categories.length}'),
              initialValue: _categoryId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Categoria'),
              items: [
                const DropdownMenuItem(value: null, child: Text('—')),
                for (final c in _categories)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: _saving
                  ? null
                  : (v) {
                      setState(() => _categoryId = v);
                      _loadSubcategories(v);
                    },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: ValueKey('sub-$_categoryId-$_subcategoryId-'
                  '${_subcategories.length}'),
              initialValue: _subcategoryId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Subcategoria'),
              items: [
                const DropdownMenuItem(value: null, child: Text('—')),
                for (final s in _subcategories)
                  DropdownMenuItem(value: s.id, child: Text(s.name)),
              ],
              onChanged: _saving || _subcategories.isEmpty
                  ? null
                  : (v) => setState(() => _subcategoryId = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesCtrl,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Observações'),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              style:
                  FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.check),
              label: const Text('Salvar conta a pagar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Campo "somente leitura" que abre um seletor ao tocar.
class _PickerField extends StatelessWidget {
  final String label;
  final String value;
  final String? hint;
  final String? helper;
  final IconData icon;
  final VoidCallback? onTap;
  const _PickerField({
    required this.label,
    required this.value,
    required this.icon,
    this.hint,
    this.helper,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          suffixIcon: Icon(icon),
        ),
        // label sempre em cima: o texto de ajuda fica no lugar do valor
        isEmpty: false,
        child: Text(
          value.isEmpty ? (hint ?? '') : value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: value.isEmpty
              ? TextStyle(color: Theme.of(context).hintColor)
              : null,
        ),
      ),
    );
  }
}

/// Busca de fornecedor (nome, fantasia ou CNPJ).
class SupplierPickerPage extends StatefulWidget {
  const SupplierPickerPage({super.key});

  @override
  State<SupplierPickerPage> createState() => _SupplierPickerPageState();
}

class _SupplierPickerPageState extends State<SupplierPickerPage> {
  final _api = ApiService.instance;
  Timer? _debounce;
  List<Supplier> _rows = const [];
  bool _loading = true;
  String? _error;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(v));
  }

  Future<void> _search(String q) async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _api.searchSuppliers(q.trim());
      if (!mounted || seq != _seq) return;
      setState(() {
        _rows = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fornecedor')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            autofocus: true,
            onChanged: _onChanged,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Nome, fantasia ou CNPJ',
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: ErrorView(_error!, onRetry: () => _search('')))
                  : _rows.isEmpty
                      ? const Center(child: Text('Nenhum fornecedor.'))
                      : ListView.separated(
                          itemCount: _rows.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final s = _rows[i];
                            final sub = [
                              if (s.tradeName.isNotEmpty &&
                                  s.tradeName != s.name)
                                s.tradeName,
                              if (s.taxId.isNotEmpty) s.taxId,
                            ].join(' · ');
                            return ListTile(
                              title: Text(s.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              subtitle: sub.isEmpty ? null : Text(sub),
                              onTap: () => Navigator.pop(context, s),
                            );
                          },
                        ),
        ),
      ]),
    );
  }
}
