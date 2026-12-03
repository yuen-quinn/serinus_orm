import 'package:serinus_orm/serinus_orm.dart';

final class TestUser {
  const TestUser({
    required this.id,
    required this.email,
    required this.createdAt,
    required this.updatedAt,
    required this.version,
    this.name,
    this.deletedAt,
  });

  final int id;
  final String email;
  final String? name;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int version;
  final DateTime? deletedAt;
}

final class TestUserInsert implements InsertValues {
  const TestUserInsert({required this.email, this.name});

  final String email;
  final String? name;

  @override
  Map<String, Object?> toColumnValues() => {
        'email': email,
        if (name != null) 'name': name,
      };
}

final EntityMeta<TestUser> testUserMeta = EntityMeta<TestUser>(
  type: TestUser,
  table: 'users',
  indexes: const [
    IndexMeta(columns: ['email'], unique: true),
  ],
  columns: const [
    ColumnMeta(
      name: 'id',
      property: 'id',
      type: ColumnType.bigint,
      primaryKey: true,
      idStrategy: IdStrategy.snowflake,
    ),
    ColumnMeta(name: 'email', property: 'email', type: ColumnType.text),
    ColumnMeta(
      name: 'name',
      property: 'name',
      type: ColumnType.text,
      nullable: true,
    ),
    ColumnMeta(
      name: 'created_at',
      property: 'createdAt',
      type: ColumnType.timestamptz,
      createdAt: true,
    ),
    ColumnMeta(
      name: 'updated_at',
      property: 'updatedAt',
      type: ColumnType.timestamptz,
      updatedAt: true,
    ),
    ColumnMeta(
      name: 'version',
      property: 'version',
      type: ColumnType.integer,
      version: true,
    ),
    ColumnMeta(
      name: 'deleted_at',
      property: 'deletedAt',
      type: ColumnType.timestamptz,
      nullable: true,
      softDelete: true,
    ),
  ],
  fromRow: (row) => TestUser(
    id: row.getInt('id'),
    email: row.getString('email'),
    name: row.getStringOrNull('name'),
    createdAt: row.getDateTime('created_at'),
    updatedAt: row.getDateTime('updated_at'),
    version: row.getInt('version'),
    deletedAt: row.getDateTimeOrNull('deleted_at'),
  ),
);

final EntityRepository<TestUser> testUsers =
    EntityRepository<TestUser>(testUserMeta);

final userFields = _TestUserFields();

final class _TestUserFields {
  final Field<int> id = Field(testUserMeta.column('id'));
  final Field<String> email = Field(testUserMeta.column('email'));
  final Field<String?> name = Field(testUserMeta.column('name'));
  final Field<DateTime> createdAt = Field(testUserMeta.column('created_at'));
  final Field<DateTime> updatedAt = Field(testUserMeta.column('updated_at'));
  final Field<int> version = Field(testUserMeta.column('version'));
  final Field<DateTime?> deletedAt =
      Field(testUserMeta.column('deleted_at'));
}
