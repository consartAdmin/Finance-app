import 'package:consart_financeiro/nfe_key.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const key = '31261212345678000190550010000458211000458215';

  test('chave da NF-e', () {
    expect(isValidNfeKey(key), isTrue);
    expect(isValidNfeKey('${key.substring(0, 43)}${(int.parse(key[43]) + 1) % 10}'), isFalse);
    expect(nfeKeyCnpj(key), '12345678000190');
    expect(nfeKeyNumber(key), '45821');
    expect(formatNfeKey(key).split(' ').length, 11);
  });
}
