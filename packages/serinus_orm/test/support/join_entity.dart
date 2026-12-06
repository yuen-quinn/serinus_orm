import 'package:serinus_orm/serinus_orm.dart';

final class JoinUser {
  const JoinUser({
    required this.id,
    required this.email,
    required this.role,
    this.deletedAt,
    this.likedPosts = const [],
  });

  final int id;
  final String email;
  final String role;
  final DateTime? deletedAt;

  /// Populated by `include(userPostLikes)`.
  final List<JoinPost> likedPosts;

  JoinUser withPosts(List<Object?> posts) => JoinUser(
    id: id,
    email: email,
    role: role,
    deletedAt: deletedAt,
    likedPosts: posts.cast<JoinPost>(),
  );
}

final class JoinPost {
  const JoinPost({
    required this.id,
    required this.authorId,
    required this.title,
    required this.published,
    required this.createdAt,
  });

  final int id;
  final int authorId;
  final String title;
  final bool published;
  final DateTime createdAt;
}

final EntityMeta<JoinUser> joinUserMeta = EntityMeta<JoinUser>(
  type: JoinUser,
  table: 'users',
  columns: const [
    ColumnMeta(
      name: 'id',
      property: 'id',
      type: ColumnType.bigint,
      primaryKey: true,
      idStrategy: IdStrategy.snowflake,
    ),
    ColumnMeta(name: 'email', property: 'email', type: ColumnType.text),
    ColumnMeta(name: 'role', property: 'role', type: ColumnType.text),
    ColumnMeta(
      name: 'deleted_at',
      property: 'deletedAt',
      type: ColumnType.timestamptz,
      nullable: true,
      softDelete: true,
    ),
  ],
  fromRow: (row) => JoinUser(
    id: row.getInt('id'),
    email: row.getString('email'),
    role: row.getString('role'),
    deletedAt: row.getDateTimeOrNull('deleted_at'),
  ),
  applyRelations: (user, relations) =>
      user.withPosts(relations['likedPosts'] as List<Object?>? ?? const []),
);

final EntityMeta<JoinPost> joinPostMeta = EntityMeta<JoinPost>(
  type: JoinPost,
  table: 'posts',
  columns: const [
    ColumnMeta(
      name: 'id',
      property: 'id',
      type: ColumnType.bigint,
      primaryKey: true,
      idStrategy: IdStrategy.snowflake,
    ),
    ColumnMeta(
      name: 'author_id',
      property: 'authorId',
      type: ColumnType.bigint,
    ),
    ColumnMeta(name: 'title', property: 'title', type: ColumnType.text),
    ColumnMeta(
      name: 'published',
      property: 'published',
      type: ColumnType.boolean,
    ),
    ColumnMeta(
      name: 'created_at',
      property: 'createdAt',
      type: ColumnType.timestamptz,
      createdAt: true,
    ),
  ],
  fromRow: (row) => JoinPost(
    id: row.getInt('id'),
    authorId: row.getInt('author_id'),
    title: row.getString('title'),
    published: row.getBool('published'),
    createdAt: row.getDateTime('created_at'),
  ),
);

final class JoinUserFields implements EntityFields<JoinUserFields> {
  JoinUserFields(this.meta, {this.qualifier})
    : id = Field(meta.column('id'), qualifier: qualifier),
      email = Field(meta.column('email'), qualifier: qualifier),
      role = Field(meta.column('role'), qualifier: qualifier),
      deletedAt = Field(meta.column('deleted_at'), qualifier: qualifier);

  @override
  final EntityMeta<JoinUser> meta;

  @override
  final String? qualifier;

  final Field<int> id;
  final Field<String> email;
  final Field<String> role;
  final Field<DateTime?> deletedAt;

  @override
  JoinUserFields withQualifier(String? qualifier) =>
      JoinUserFields(meta, qualifier: qualifier);

  @override
  Map<String, String> get columnNames => const {
    'id': 'id',
    'email': 'email',
    'role': 'role',
    'deletedAt': 'deleted_at',
  };
}

final class JoinPostFields implements EntityFields<JoinPostFields> {
  JoinPostFields(this.meta, {this.qualifier})
    : id = Field(meta.column('id'), qualifier: qualifier),
      authorId = Field(meta.column('author_id'), qualifier: qualifier),
      title = Field(meta.column('title'), qualifier: qualifier),
      published = Field(meta.column('published'), qualifier: qualifier),
      createdAt = Field(meta.column('created_at'), qualifier: qualifier);

  @override
  final EntityMeta<JoinPost> meta;

  @override
  final String? qualifier;

  final Field<int> id;
  final Field<int> authorId;
  final Field<String> title;
  final Field<bool> published;
  final Field<DateTime> createdAt;

  @override
  JoinPostFields withQualifier(String? qualifier) =>
      JoinPostFields(meta, qualifier: qualifier);

  @override
  Map<String, String> get columnNames => const {
    'id': 'id',
    'authorId': 'author_id',
    'title': 'title',
    'published': 'published',
    'createdAt': 'created_at',
  };
}

final JoinUserFields joinUserFields = JoinUserFields(joinUserMeta);
final JoinPostFields joinPostFields = JoinPostFields(joinPostMeta);

final RelationRef<JoinUser, JoinPost, JoinPostFields> userPosts = RelationRef(
  parent: joinUserMeta,
  target: joinPostMeta,
  fields: joinPostFields,
  kind: RelationKind.hasMany,
  property: 'posts',
  localKey: 'id',
  foreignKey: 'author_id',
  localValue: (user) => user.id,
  targetValue: (post) => post.authorId,
);

final RelationRef<JoinPost, JoinUser, JoinUserFields> postAuthor = RelationRef(
  parent: joinPostMeta,
  target: joinUserMeta,
  fields: joinUserFields,
  kind: RelationKind.belongsTo,
  property: 'author',
  localKey: 'id',
  foreignKey: 'author_id',
  localValue: (post) => post.authorId,
  targetValue: (user) => user.id,
);

DbRow joinPostRow(int id) => DbRow({
  'id': id,
  'author_id': 1,
  'title': 'Post $id',
  'published': true,
  'created_at': DateTime.utc(2026),
});

DbRow joinUserRow(int id) => DbRow({
  'id': id,
  'email': 'u$id@example.com',
  'role': 'admin',
  'deleted_at': null,
});

/// Join table metadata used to exercise many-to-many loading.
final userPostLikesThrough = ManyToManyMeta(
  table: 'post_likes',
  alias: 'post_likes',
  sourceKey: 'user_id',
  targetKey: 'post_id',
  sourceValue: (parent) => (parent as JoinUser).id,
);

final userPostLikes = RelationRef<JoinUser, JoinPost, JoinPostFields>(
  parent: joinUserMeta,
  target: joinPostMeta,
  fields: joinPostFields,
  kind: RelationKind.hasMany,
  property: 'likedPosts',
  localKey: 'id',
  foreignKey: 'id',
  localValue: (user) => user.id,
  targetValue: (post) => post.id,
  through: userPostLikesThrough,
);
