import 'package:build/build.dart';
import 'package:source_gen/source_gen.dart';

import 'src/entity_generator.dart';

/// Creates the `serinus_orm` builder.
Builder serinusOrmBuilder(BuilderOptions options) =>
    SharedPartBuilder([SerinusOrmGenerator()], 'orm');
