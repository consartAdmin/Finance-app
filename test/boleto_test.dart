import 'package:consart_financeiro/boleto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const barcode = '23798130500000381783381260082716849100006330';
  const line = '23793381286008271684091000063304813050000038178';

  test('código de barras ↔ linha digitável (boleto bancário)', () {
    expect(barcodeToDigitableLine(barcode), line);
    expect(toBarcode44(line), barcode);
    expect(formatDigitableLine(barcode),
        '23793.38128 60082.716840 91000.063304 8 13050000038178');
    expect(barcodeValue(barcode), 381.78);
    expect(isPlausibleBarcode(barcode), isTrue);
    // leitura com um dígito trocado não passa no DV geral
    expect(isPlausibleBarcode('2379813050000038178338126008271684910000633' '1'),
        isFalse);
  });

  test('convênio (48 dígitos)', () {
    const conv = '83620000000667800481001809756573100158963933';
    final l = barcodeToDigitableLine(conv)!;
    expect(l.length, 48);
    expect(toBarcode44(l), conv);
    expect(isPlausibleBarcode(conv), isTrue);
  });

  test('tamanhos', () {
    expect(isValidBoletoLength('123'), isFalse);
    expect(isValidBoletoLength(line), isTrue);
    expect(toBarcode44('123'), isNull);
  });

  test('vencimento pelo fator (ciclo desde 22/02/2025)', () {
    // fator 1305 = 22/02/2025 + 305 dias
    expect(barcodeDueDate(barcode), DateTime(2025, 12, 24));
    expect(barcodeDueDate(line), DateTime(2025, 12, 24));
    // convênio não traz vencimento
    expect(barcodeDueDate('83620000000667800481001809756573100158963933'),
        isNull);
  });
}
