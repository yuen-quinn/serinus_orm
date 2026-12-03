import 'package:serinus_orm_cli/serinus_orm_cli.dart';
import 'package:test/test.dart';

void main() {
  test('parses supported commands', () {
    expect(parseMigrationCommand([]), MigrationCommand.help);
    expect(parseMigrationCommand(['up']), MigrationCommand.up);
    expect(parseMigrationCommand(['down']), MigrationCommand.down);
    expect(parseMigrationCommand(['status']), MigrationCommand.status);
    expect(parseMigrationCommand(['generate']), MigrationCommand.generate);
    expect(parseMigrationCommand(['--help']), MigrationCommand.help);
  });

  test('rejects unknown commands', () {
    expect(
      () => parseMigrationCommand(['drop-everything']),
      throwsA(isA<FormatException>()),
    );
  });
}
