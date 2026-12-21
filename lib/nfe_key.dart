/// Chave de acesso da NF-e (44 dígitos, código de barras CODE-128 da DANFE).
library;

import 'boleto.dart' show onlyDigits;

/// Confere tamanho, DV (módulo 11) e modelo 55 (NF-e).
bool isValidNfeKey(String? value) {
  final d = onlyDigits(value);
  if (d.length != 44) return false;
  if (d.substring(20, 22) != '55') return false;
  var sum = 0;
  var weight = 2;
  for (var i = 42; i >= 0; i--) {
    sum += int.parse(d[i]) * weight;
    weight = weight == 9 ? 2 : weight + 1;
  }
  final rest = sum % 11;
  final dv = rest < 2 ? 0 : 11 - rest;
  return dv == int.parse(d[43]);
}

/// 0000 0000 ... em blocos de 4 (como na DANFE).
String formatNfeKey(String? value) {
  final d = onlyDigits(value);
  final out = StringBuffer();
  for (var i = 0; i < d.length; i += 4) {
    if (i > 0) out.write(' ');
    out.write(d.substring(i, i + 4 > d.length ? d.length : i + 4));
  }
  return out.toString();
}

/// CNPJ do emitente gravado na chave (posições 7–20).
String nfeKeyCnpj(String? value) {
  final d = onlyDigits(value);
  return d.length == 44 ? d.substring(6, 20) : '';
}

/// Número da nota gravado na chave (posições 26–34).
String nfeKeyNumber(String? value) {
  final d = onlyDigits(value);
  return d.length == 44 ? int.parse(d.substring(25, 34)).toString() : '';
}
