import 'package:flutter/material.dart';

import 'api_service.dart';
import 'models.dart';
import 'nfe_key.dart';
import 'scan_boleto_page.dart';
import 'ui.dart';

/// Contas a pagar pela DANFE: lê a chave de acesso pela câmera, o ERP acha a
/// NF-e (Gestão DF-e) e cria uma conta por duplicata, com o fornecedor do
/// cadastro (ou cadastrado pelos dados da nota).
class NfePayablePage extends StatefulWidget {
  const NfePayablePage({super.key});

  @override
  State<NfePayablePage> createState() => _NfePayablePageState();
}

class _NfePayablePageState extends State<NfePayablePage> {
  final _api = ApiService.instance;

  String _key = '';
  NfeLookup? _nfe;
  bool _loading = false;
  String? _error;
  bool _saving = false;
  bool _requesting = false;

  final _selected = <int>{};
  List<Option> _categories = const [];
  List<Option> _subcategories = const [];
  String? _categoryId;
  String? _subcategoryId;

  @override
  void initState() {
    super.initState();
    _loadCategories();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  Future<void> _loadCategories() async {
    try {
      final c = await _api.cashCategories();
      if (mounted) setState(() => _categories = c);
    } catch (_) {}
  }

  Future<void> _loadSubcategories(String? categoryId, {String? select}) async {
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
      MaterialPageRoute(
          builder: (_) => const ScanBoletoPage(kind: ScanKind.nfe)),
    );
    if (code == null || !mounted) return;
    _key = code;
    await _lookup();
  }

  Future<void> _lookup() async {
    setState(() {
      _loading = true;
      _error = null;
      _nfe = null;
      _selected.clear();
    });
    try {
      final n = await _api.nfeLookup(_key);
      if (!mounted) return;
      setState(() {
        _nfe = n;
        _loading = false;
        // sem contas da nota ainda: todas as parcelas marcadas
        if (n.existing.isEmpty) {
          _selected.addAll(List.generate(n.installments.length, (i) => i));
        }
      });
      final s = n.supplier;
      if (s != null &&
          s.categoryId.isNotEmpty &&
          _categories.any((c) => c.id == s.categoryId)) {
        setState(() => _categoryId = s.categoryId);
        _loadSubcategories(s.categoryId, select: s.subcategoryId);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _requestXml() async {
    setState(() => _requesting = true);
    try {
      await _api.nfeRequestXml(_key);
      if (mounted) {
        showSnack(context,
            'Ciência enviada. O XML chega em alguns minutos: leia a DANFE de novo depois.');
      }
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  Future<void> _create() async {
    final n = _nfe!;
    final parts = [
      for (var i = 0; i < n.installments.length; i++)
        if (_selected.contains(i)) n.installments[i],
    ];
    if (parts.isEmpty) return;
    setState(() => _saving = true);
    try {
      final created = await _api.createPayablesFromNfe({
        'key': n.key,
        'installments': [
          for (final p in parts)
            {
              'code': p.code,
              'due_date': p.due == null ? null : isoDate(p.due!),
              'value': p.value,
            }
        ],
        if (_categoryId != null) 'category_id': int.tryParse(_categoryId!),
        if (_subcategoryId != null)
          'subcategory_id': int.tryParse(_subcategoryId!),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text('$created ${created == 1 ? 'conta criada' : 'contas criadas'} '
                'da NF ${n.number}. Leia o boleto de cada parcela para a baixa '
                'automática pelo Asaas.'),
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
    return Scaffold(
      appBar: AppBar(title: const Text('Contas pela nota fiscal')),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: ErrorView(_error!, onRetry: _lookup));
    }
    final n = _nfe;
    if (n == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Leia o código de barras da DANFE para buscar a nota.',
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Ler a DANFE'),
            ),
          ]),
        ),
      );
    }

    final theme = Theme.of(context);
    final blocked = n.existing.isNotEmpty;
    final selectedTotal = [
      for (var i = 0; i < n.installments.length; i++)
        if (_selected.contains(i)) n.installments[i].value,
    ].fold<double>(0, (a, b) => a + b);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.description_outlined),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        'NF-e ${n.number}'
                        '${n.series.isEmpty ? '' : ' · série ${n.series}'}',
                        style: theme.textTheme.titleSmall),
                  ),
                  TextButton.icon(
                    onPressed: _scan,
                    icon: const Icon(Icons.qr_code_scanner, size: 18),
                    label: const Text('Outra'),
                  ),
                ]),
                const SizedBox(height: 4),
                Text(n.emitterName, style: theme.textTheme.titleMedium),
                Text('CNPJ ${_cnpj(n.emitterCnpj)}',
                    style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: _kv('Emissão', formatDate(n.issueDate))),
                  Expanded(child: _kv('Valor da nota', money(n.total))),
                ]),
                const SizedBox(height: 8),
                Text(formatNfeKey(n.key),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(fontFamily: 'monospace')),
              ],
            ),
          ),
        ),
        if (blocked)
          _notice(
            icon: Icons.block,
            color: theme.colorScheme.error,
            title: 'Esta nota já tem ${n.existing.length} '
                '${n.existing.length == 1 ? 'conta a pagar' : 'contas a pagar'}',
            text: [
              for (final e in n.existing)
                '• Venc. ${formatDate(e.due)} · ${money(e.value)}'
                    '${e.origin.isEmpty ? '' : ' · ${e.origin}'}',
            ].join('\n'),
          )
        else if (n.inboundId > 0)
          _notice(
            icon: Icons.info_outline,
            color: theme.colorScheme.primary,
            title: 'Nota de Entrada ${n.inboundId} já lançada',
            text: 'Ela ainda não gerou contas a pagar. As contas criadas aqui '
                'serão usadas pela Nota de Entrada (não duplica).',
          ),
        if (!n.hasXml)
          _notice(
            icon: Icons.cloud_download_outlined,
            color: Colors.orange.shade800,
            title: 'O ERP só tem o resumo desta nota',
            text: 'As parcelas vêm no XML completo. Dê ciência para a SEFAZ '
                'liberar o XML.',
            action: FilledButton.tonal(
              onPressed: _requesting ? null : _requestXml,
              child: Text(
                  _requesting ? 'Enviando...' : 'Dar ciência e buscar o XML'),
            ),
          ),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
              n.supplier != null
                  ? Icons.check_circle
                  : Icons.person_add_alt_1_outlined,
              color: n.supplier != null
                  ? Colors.green.shade700
                  : theme.colorScheme.primary),
          title: Text(n.supplier?.name ?? 'Fornecedor novo'),
          subtitle: Text(n.supplier != null
              ? 'Fornecedor do cadastro (mesmo CNPJ)'
              : 'Será cadastrado com os dados da nota (CNPJ, razão social, '
                  'endereço).'),
        ),
        if (n.installments.isNotEmpty) ...[
          Text('Parcelas da nota', style: theme.textTheme.titleSmall),
          for (var i = 0; i < n.installments.length; i++)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _selected.contains(i),
              onChanged: blocked || _saving
                  ? null
                  : (v) => setState(
                      () => v == true ? _selected.add(i) : _selected.remove(i)),
              title: Text('Parcela ${n.installments[i].code}'),
              subtitle: Text('Vencimento ${formatDate(n.installments[i].due)}'),
              secondary: Text(money(n.installments[i].value),
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w600)),
            ),
          const Divider(),
        ],
        const SizedBox(height: 8),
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
          key: ValueKey(
              'sub-$_categoryId-$_subcategoryId-${_subcategories.length}'),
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
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: blocked || _saving || _selected.isEmpty ? null : _create,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.check),
          label: Text(_selected.isEmpty
              ? 'Criar contas a pagar'
              : 'Criar ${_selected.length} '
                  '${_selected.length == 1 ? 'conta' : 'contas'} · '
                  '${money(selectedTotal)}'),
        ),
      ],
    );
  }

  static String _cnpj(String d) => d.length == 14
      ? '${d.substring(0, 2)}.${d.substring(2, 5)}.${d.substring(5, 8)}/'
          '${d.substring(8, 12)}-${d.substring(12)}'
      : d;

  Widget _kv(String k, String v) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(k, style: theme.textTheme.labelSmall),
      Text(v, style: theme.textTheme.bodyLarge),
    ]);
  }

  Widget _notice({
    required IconData icon,
    required Color color,
    required String title,
    required String text,
    Widget? action,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        border: Border.all(color: color.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style:
                        TextStyle(color: color, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(text),
                if (action != null) ...[const SizedBox(height: 8), action],
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
