/// A type-safe, SQL-free PostgreSQL ORM for Serinus.
///
/// Application code never writes SQL. Entity access goes through generated
/// static gateways such as `Users`, `Posts` or `Orders`, bound to the current
/// transaction by [OrmContext].
library;

export 'src/annotations/annotations.dart';
export 'src/config/orm_config.dart';
export 'src/dialect/dialect.dart';
export 'src/id/id_generator.dart';
export 'src/id/snowflake.dart';
export 'src/metadata/metadata.dart';
export 'src/migration/migration.dart';
export 'src/migration/migration_runner.dart';
export 'src/migration/migration_store.dart';
export 'src/query/query.dart';
export 'src/runtime/errors.dart';
export 'src/runtime/orm.dart';
export 'src/runtime/orm_context.dart';
export 'src/runtime/orm_session.dart';
export 'src/schema/migration_code_generator.dart';
export 'src/schema/schema_differ.dart';
export 'src/schema/schema_introspector.dart';
export 'src/schema/schema_snapshot.dart';
export 'src/schema/schema_sync.dart';
export 'src/serinus/orm_middleware.dart';
export 'src/serinus/orm_module.dart';
