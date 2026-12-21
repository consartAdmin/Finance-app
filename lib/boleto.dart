/// Linha digitável x código de barras de boletos (mesma regra do ERP,
/// backend/utils/boletoCode.js).
///
/// - 44 dígitos: código de barras (o que a câmera lê, formato ITF)
/// - 47 dígitos: linha digitável de boleto bancário
/// - 48 dígitos: linha de convênio/concessionária (começa com 8)
library;

String onlyDigits(String? v) => (v ?? '').replaceAll(RegExp(r'\D'), '');

int _mod10(String digits) {
  var sum = 0;
  var weight = 2;
  for (var i = digits.length - 1; i >= 0; i--) {
    var n = int.parse(digits[i]) * weight;
    if (n > 9) n = n ~/ 10 + n % 10;
    sum += n;
    weight = weight == 2 ? 1 : 2;
  }
  return (10 - sum % 10) % 10;
}

int _mod11Convenio(String digits) {
  var sum = 0;
  var weight = 2;
  for (var i = digits.length - 1; i >= 0; i--) {
    sum += int.parse(digits[i]) * weight;
    weight = weight == 9 ? 2 : weight + 1;
  }
  final rest = sum % 11;
  return rest == 0 || rest == 1 ? 0 : 11 - rest;
}

/// DV geral do código de barras de boleto bancário (posição 5).
int _mod11Bancario(String digits) {
  var sum = 0;
  var weight = 2;
  for (var i = digits.length - 1; i >= 0; i--) {
    sum += int.parse(digits[i]) * weight;
    weight = weight == 9 ? 2 : weight + 1;
  }
  final dv = 11 - sum % 11;
  return dv == 0 || dv >= 10 ? 1 : dv;
}

/// Linha (47/48) ou código de barras (44) → 44 dígitos do código de barras.
String? toBarcode44(String? value) {
  final d = onlyDigits(value);
  if (d.length == 44) return d;
  if (d.length == 47) {
    return d.substring(0, 4) +
        d[32] +
        d.substring(33, 47) +
        d.substring(4, 9) +
        d.substring(10, 20) +
        d.substring(21, 31);
  }
  if (d.length == 48) {
    return d.substring(0, 11) +
        d.substring(12, 23) +
        d.substring(24, 35) +
        d.substring(36, 47);
  }
  return null;
}

/// Código de barras (44) → linha digitável (47 ou 48 dígitos, sem pontuação).
String? barcodeToDigitableLine(String? value) {
  final b = toBarcode44(value);
  if (b == null) return null;

  if (b[0] == '8') {
    final useMod10 = b[2] == '6' || b[2] == '7';
    final out = StringBuffer();
    for (var i = 0; i < 4; i++) {
      final block = b.substring(i * 11, i * 11 + 11);
      out
        ..write(block)
        ..write(useMod10 ? _mod10(block) : _mod11Convenio(block));
    }
    return out.toString();
  }

  final f1 = b.substring(0, 4) + b.substring(19, 24);
  final f2 = b.substring(24, 34);
  final f3 = b.substring(34, 44);
  return '$f1${_mod10(f1)}$f2${_mod10(f2)}$f3${_mod10(f3)}${b[4]}${b.substring(5, 19)}';
}

/// Linha digitável com a pontuação usual, para mostrar.
String formatDigitableLine(String? value) {
  final line = barcodeToDigitableLine(value);
  if (line == null) return onlyDigits(value);
  if (line.length == 48) {
    return [
      for (var i = 0; i < 48; i += 12) line.substring(i, i + 12),
    ].join(' ');
  }
  return '${line.substring(0, 5)}.${line.substring(5, 10)} '
      '${line.substring(10, 15)}.${line.substring(15, 21)} '
      '${line.substring(21, 26)}.${line.substring(26, 32)} '
      '${line[32]} ${line.substring(33)}';
}

/// Valor (R$) gravado no código de barras; 0 quando o boleto não traz valor.
double? barcodeValue(String? value) {
  final b = toBarcode44(value);
  if (b == null) return null;
  final cents = b[0] == '8' ? b.substring(4, 15) : b.substring(9, 19);
  return int.parse(cents) / 100;
}

bool isValidBoletoLength(String? value) {
  final n = onlyDigits(value).length;
  return n == 44 || n == 47 || n == 48;
}

/// Confere o código de barras lido pela câmera (44 dígitos). Para boleto
/// bancário valida o DV geral; para convênio só o tamanho e o "8" inicial
/// (a leitura é confirmada por duas leituras iguais na tela da câmera).
bool isPlausibleBarcode(String code) {
  final d = onlyDigits(code);
  if (d.length != 44) return false;
  if (d[0] == '8') return true;
  final dv = int.parse(d[4]);
  return _mod11Bancario(d.substring(0, 4) + d.substring(5)) == dv;
}

/// Vencimento gravado no código de barras do boleto bancário (fator de
/// vencimento, posições 6–9). Desde 22/02/2025 o fator recomeçou em 1000
/// (FEBRABAN). Boleto de convênio (começa com 8) e fator 0000 não trazem
/// vencimento: devolve null.
DateTime? barcodeDueDate(String? value) {
  final b = toBarcode44(value);
  if (b == null || b[0] == '8') return null;
  final factor = int.parse(b.substring(5, 9));
  if (factor < 1000) return null;
  final base = DateTime.utc(2025, 2, 22);
  final d = base.add(Duration(days: factor - 1000));
  return DateTime(d.year, d.month, d.day);
}
