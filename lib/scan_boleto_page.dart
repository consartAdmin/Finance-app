import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'boleto.dart';

/// Lê o código de barras do boleto pela câmera (formato ITF, 44 dígitos).
/// Devolve os dígitos (44 do código de barras, ou 47/48 se digitados).
class ScanBoletoPage extends StatefulWidget {
  const ScanBoletoPage({super.key});

  @override
  State<ScanBoletoPage> createState() => _ScanBoletoPageState();
}

class _ScanBoletoPageState extends State<ScanBoletoPage> {
  final _controller = MobileScannerController(
    // boleto = Interleaved 2 of 5 com 44 dígitos (iOS: i2of5; Android: ITF)
    formats: const [BarcodeFormat.itf2of5, BarcodeFormat.itf14],
    detectionSpeed: DetectionSpeed.normal,
  );

  String? _lastCode;
  int _hits = 0;
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final code = onlyDigits(b.rawValue);
      if (!isPlausibleBarcode(code)) continue;
      // duas leituras iguais seguidas: evita gravar uma leitura parcial
      if (code == _lastCode) {
        _hits++;
      } else {
        _lastCode = code;
        _hits = 1;
      }
      if (_hits >= 2) {
        _done = true;
        HapticFeedback.mediumImpact();
        Navigator.pop(context, code);
      }
      return;
    }
  }

  Future<void> _typeManually() async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Digitar linha digitável'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLines: 3,
          minLines: 2,
          decoration: const InputDecoration(
            hintText: '47 ou 48 números (ou os 44 do código de barras)',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              final d = onlyDigits(ctrl.text);
              if (!isValidBoletoLength(d)) {
                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                    content: Text('Confira: são 47 ou 48 números.')));
                return;
              }
              Navigator.pop(ctx, d);
            },
            child: const Text('Usar'),
          ),
        ],
      ),
    );
    if (result != null && mounted) {
      _done = true;
      Navigator.pop(context, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Ler código de barras'),
        actions: [
          IconButton(
            tooltip: 'Lanterna',
            onPressed: () => _controller.toggleTorch(),
            icon: const Icon(Icons.flashlight_on_outlined),
          ),
        ],
      ),
      body: Stack(children: [
        MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Não foi possível abrir a câmera '
                '(${error.errorCode.name}). Verifique a permissão do app '
                'ou digite a linha.',
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
        // faixa horizontal para encaixar o código de barras
        Center(
          child: FractionallySizedBox(
            widthFactor: 0.92,
            child: AspectRatio(
              aspectRatio: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.greenAccent, width: 2),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 24,
          child: SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text(
                'Encaixe o código de barras do boleto na faixa verde.\n'
                'Vire o celular se o código for comprido.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _typeManually,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white70),
                ),
                icon: const Icon(Icons.keyboard),
                label: const Text('Digitar a linha'),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
