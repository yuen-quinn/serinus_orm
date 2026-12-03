import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

final class JsonThing {
  const JsonThing({required this.id, required this.settings});

  final int id;
  final Map<String, Object?> settings;
}

final EntityMeta<JsonThing> jsonThingMeta = EntityMeta<JsonThing>(
  type: JsonThing,
  table: 'json_things',
  columns: const [
    ColumnMeta(
      name: 'id',
      property: 'id',
      type: ColumnType.bigint,
      primaryKey: true,
      idStrategy: IdStrategy.snowflake,
    ),
    ColumnMeta(
      name: 'settings',
      property: 'settings',
      type: ColumnType.jsonb,
    ),
  ],
  fromRow: (row) => JsonThing(
    id: row.getInt('id'),
    settings: row.getMapOrNull('settings') ?? const {},
  ),
);

final JsonThingFields jsonFields = JsonThingFields();

final class JsonThingFields {
  final Field<int> id = Field(jsonThingMeta.column('id'));
  final Field<Map<String, Object?>> settings =
      Field(jsonThingMeta.column('settings'));
}

void main() {
  late FakeSession session;

  setUp(() {
    session = FakeSession();
    OrmContext.setDefault(session);
  });

  tearDown(OrmContext.clearDefault);

  Future<List<JsonThing>> query(
    Predicate Function(JsonThingFields) predicate,
  ) {
    return EntityQuery<JsonThing>(session, jsonThingMeta)
        .where(predicate(jsonFields))
        .toList();
  }

  test('compares a JSON string path', () async {
    await query((f) => f.settings.jsonAt('theme').eq('dark'));

    expect(
      session.lastSql,
      contains('("settings"->>\'theme\') = \$1'),
    );
    expect(session.lastParameters, ['dark']);
  });

  test('casts numeric and boolean paths', () async {
    await query((f) => f.settings.jsonAt('age').gte(18));
    expect(
      session.lastSql,
      contains('("settings"->>\'age\')::numeric >= \$1'),
    );

    await query((f) => f.settings.jsonAt('enabled').eq(true));
    expect(
      session.lastSql,
      contains('("settings"->>\'enabled\')::boolean = \$1'),
    );
  });

  test('supports nested paths', () async {
    await query((f) => f.settings.jsonAt('profile').at('name').eq('Alex'));

    expect(
      session.lastSql,
      contains('("settings"->\'profile\'->>\'name\') = \$1'),
    );
  });

  test('supports jsonb containment', () async {
    await query((f) => f.settings.jsonAt('tags').contains(['dart', 'orm']));

    expect(
      session.lastSql,
      contains('"settings"->\'tags\' @> \$1::jsonb'),
    );
    expect(session.lastParameters, ['["dart","orm"]']);
  });

  test('projects a JSON path', () async {
    await EntityQuery<JsonThing>(session, jsonThingMeta)
        .project(
          jsonFields,
          (f) => [f.settings.jsonAt('theme').named('theme')],
        )
        .toList();

    expect(
      session.lastSql,
      'SELECT "settings"->>\'theme\' AS "theme" FROM "json_things"',
    );
  });
}
