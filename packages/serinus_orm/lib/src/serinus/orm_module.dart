import 'package:serinus/serinus.dart';

import '../config/orm_config.dart';
import '../runtime/orm.dart';
import '../runtime/orm_context.dart';

/// Registers a PostgreSQL connection with a Serinus application.
///
/// The module installs the default session so generated static gateways such
/// as `Users` can be used without passing a connection.
class OrmModule extends Module {
  OrmModule._(this.config, {this.name = 'default'})
      : super(
          isGlobal: true,
          token: name == 'default' ? 'OrmModule' : 'OrmModule_$name',
        );

  factory OrmModule.forRoot(
    OrmConfig config, {
    String name = 'default',
  }) {
    return OrmModule._(config, name: name);
  }

  final OrmConfig config;
  final String name;

  @override
  Future<DynamicModule> registerAsync(ApplicationConfig config) async {
    final orm = await Orm.connect(this.config);
    if (name == 'default') {
      OrmContext.setDefault(orm.session);
    }

    return DynamicModule(
      providers: [
        Provider.forValue<Orm>(
          orm,
          name: name == 'default' ? null : name,
        ),
      ],
      exports: [
        Export.value<Orm>(name == 'default' ? null : name),
      ],
    );
  }
}
