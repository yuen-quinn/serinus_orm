// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'entities.dart';

// **************************************************************************
// SerinusOrmGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND.

final EntityMeta<User> $UserMeta = EntityMeta<User>(
  type: User,
  table: 'users',
  columns: const [
    ColumnMeta(
      name: 'id',
      property: 'id',
      type: ColumnType.bigint,
      primaryKey: true,
      idStrategy: IdStrategy.snowflake,
    ),
    ColumnMeta(
      name: 'email',
      property: 'email',
      type: ColumnType.text,
      unique: true,
      length: 255,
    ),
    ColumnMeta(
      name: 'display_name',
      property: 'displayName',
      type: ColumnType.text,
    ),
    ColumnMeta(name: 'role', property: 'role', type: ColumnType.text),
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
  ],
  relations: const [
    RelationMeta(
      kind: RelationKind.hasMany,
      property: 'posts',
      target: Post,
      foreignKey: 'author_id',
      localKey: 'id',
    ),
  ],
  indexes: const [
    IndexMeta(columns: ['email'], unique: true, method: IndexMethod.btree),
  ],
  fromRow: (row) => User(
    id: row.getInt('id'),
    email: row.getString('email'),
    displayName: row.getString('display_name'),
    role: Role.values.byName(row.getString('role')),
    createdAt: row.getDateTime('created_at'),
    updatedAt: row.getDateTime('updated_at'),
    version: row.getInt('version'),
  ),
  applyRelations: (entity, relations) => User(
    id: entity.id,
    email: entity.email,
    displayName: entity.displayName,
    role: entity.role,
    createdAt: entity.createdAt,
    updatedAt: entity.updatedAt,
    version: entity.version,
    posts: (relations['posts'] as List<Post>?) ?? entity.posts,
  ),
);

final $UserFields $userFields = $UserFields($UserMeta);

final class $UserFields {
  $UserFields(EntityMeta<User> meta)
    : id = Field(meta.column('id')),
      email = Field(meta.column('email')),
      displayName = Field(meta.column('display_name')),
      role = Field(meta.column('role')),
      createdAt = Field(meta.column('created_at')),
      updatedAt = Field(meta.column('updated_at')),
      version = Field(meta.column('version'));
  final Field<int> id;
  final Field<String> email;
  final Field<String> displayName;
  final Field<Role> role;
  final Field<DateTime> createdAt;
  final Field<DateTime> updatedAt;
  final Field<int> version;
}

final class UserInsert implements InsertValues {
  const UserInsert({
    required this.email,
    required this.displayName,
    required this.role,
  });
  final String email;
  final String displayName;
  final Role role;

  @override
  Map<String, Object?> toColumnValues() => {
    'email': email,
    'display_name': displayName,
    'role': role.name,
  };
}

final class UserQuery {
  UserQuery(this._query);

  final EntityQuery<User> _query;

  UserQuery where(Predicate Function($UserFields) predicate) =>
      UserQuery(_query.where(predicate($userFields)));

  UserQuery orderBy(OrderBy Function($UserFields) order) =>
      UserQuery(_query.orderBy(order($userFields)));

  UserQuery limit(int count) => UserQuery(_query.limit(count));

  UserQuery offset(int count) => UserQuery(_query.offset(count));

  UserQuery withDeleted() => UserQuery(_query.withDeleted());

  UserQuery include<R, F>(RelationRef<User, R, F> relation) =>
      UserQuery(_query.include(relation));

  ProjectedQuery<User, $UserFields> select(
    List<Selection> Function($UserFields) selections,
  ) => _query.project($userFields, selections);

  UserQuery forUpdate({bool skipLocked = false}) =>
      UserQuery(_query.forUpdate(skipLocked: skipLocked));

  Future<Page<User>> paginate({int page = 1, int pageSize = 20}) =>
      _query.paginate(page: page, pageSize: pageSize);

  Future<CursorPage<User>> paginateAfter({
    Object? cursor,
    int limit = 20,
    bool ascending = true,
  }) => _query.paginateAfter(
    key: $userFields.id,
    keyOf: (entity) => entity.id,
    cursor: cursor,
    limit: limit,
    ascending: ascending,
  );

  Future<List<User>> toList() => _query.toList();

  Future<User?> firstOrNull() => _query.firstOrNull();

  Future<User> first() => _query.first();

  Future<int> count() => _query.count();

  Future<bool> exists() => _query.exists();

  Future<int> delete() => _query.delete();

  Future<int> update(List<Assignment> Function($UserFields) assignments) =>
      _query.update(assignments($userFields));
}

final class Users {
  const Users._();

  static final EntityRepository<User> _repository = EntityRepository($UserMeta);

  static final RelationRef<User, Post, $PostFields> posts = RelationRef(
    parent: $UserMeta,
    target: $PostMeta,
    fields: $postFields,
    kind: RelationKind.hasMany,
    property: 'posts',
    localKey: 'id',
    foreignKey: 'author_id',
    localValue: (entity) => entity.id,
    targetValue: (entity) => entity.authorId,
  );

  static UserQuery query() =>
      UserQuery(EntityQuery<User>(OrmContext.session, $UserMeta));

  static UserQuery where(Predicate Function($UserFields) predicate) =>
      query().where(predicate);

  static Future<User?> findByPk(Object id) => _repository.findByPk(id);

  static Future<User> insert(UserInsert values) => _repository.insert(values);

  static Future<List<User>> insertMany(List<UserInsert> values) =>
      _repository.insertMany(values);

  static Future<User?> upsert(
    UserInsert values, {
    required List<String> conflictColumns,
    List<String> updateColumns = const [],
    bool updateAll = false,
  }) => _repository.upsert(
    values,
    conflictColumns: conflictColumns,
    updateColumns: updateColumns,
    updateAll: updateAll,
  );

  static ProjectedQuery<User, $UserFields> select(
    List<Selection> Function($UserFields) selections,
  ) => query().select(selections);

  static Future<Page<User>> paginate({int page = 1, int pageSize = 20}) =>
      query().paginate(page: page, pageSize: pageSize);

  static Future<CursorPage<User>> paginateAfter({
    Object? cursor,
    int limit = 20,
    bool ascending = true,
  }) =>
      query().paginateAfter(cursor: cursor, limit: limit, ascending: ascending);

  static Future<int> count() => query().count();

  static Future<int> nextId() => OrmContext.session.ids.nextId();
}

// GENERATED CODE - DO NOT MODIFY BY HAND.

final EntityMeta<Post> $PostMeta = EntityMeta<Post>(
  type: Post,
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
      name: 'body',
      property: 'body',
      type: ColumnType.text,
      nullable: true,
    ),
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
  relations: const [
    RelationMeta(
      kind: RelationKind.belongsTo,
      property: 'author',
      target: User,
      foreignKey: 'author_id',
      localKey: 'id',
    ),
  ],
  fromRow: (row) => Post(
    id: row.getInt('id'),
    authorId: row.getInt('author_id'),
    title: row.getString('title'),
    body: row.getStringOrNull('body'),
    published: row.getBool('published'),
    createdAt: row.getDateTime('created_at'),
  ),
  applyRelations: (entity, relations) => Post(
    id: entity.id,
    authorId: entity.authorId,
    title: entity.title,
    body: entity.body,
    published: entity.published,
    createdAt: entity.createdAt,
    author: (relations['author'] as User?) ?? entity.author,
  ),
);

final $PostFields $postFields = $PostFields($PostMeta);

final class $PostFields {
  $PostFields(EntityMeta<Post> meta)
    : id = Field(meta.column('id')),
      authorId = Field(meta.column('author_id')),
      title = Field(meta.column('title')),
      body = Field(meta.column('body')),
      published = Field(meta.column('published')),
      createdAt = Field(meta.column('created_at'));
  final Field<int> id;
  final Field<int> authorId;
  final Field<String> title;
  final Field<String?> body;
  final Field<bool> published;
  final Field<DateTime> createdAt;
}

final class PostInsert implements InsertValues {
  const PostInsert({
    required this.authorId,
    required this.title,
    this.body,
    required this.published,
  });
  final int authorId;
  final String title;
  final String? body;
  final bool published;

  @override
  Map<String, Object?> toColumnValues() => {
    'author_id': authorId,
    'title': title,
    if (body != null) 'body': body,
    'published': published,
  };
}

final class PostQuery {
  PostQuery(this._query);

  final EntityQuery<Post> _query;

  PostQuery where(Predicate Function($PostFields) predicate) =>
      PostQuery(_query.where(predicate($postFields)));

  PostQuery orderBy(OrderBy Function($PostFields) order) =>
      PostQuery(_query.orderBy(order($postFields)));

  PostQuery limit(int count) => PostQuery(_query.limit(count));

  PostQuery offset(int count) => PostQuery(_query.offset(count));

  PostQuery withDeleted() => PostQuery(_query.withDeleted());

  PostQuery include<R, F>(RelationRef<Post, R, F> relation) =>
      PostQuery(_query.include(relation));

  ProjectedQuery<Post, $PostFields> select(
    List<Selection> Function($PostFields) selections,
  ) => _query.project($postFields, selections);

  PostQuery forUpdate({bool skipLocked = false}) =>
      PostQuery(_query.forUpdate(skipLocked: skipLocked));

  Future<Page<Post>> paginate({int page = 1, int pageSize = 20}) =>
      _query.paginate(page: page, pageSize: pageSize);

  Future<CursorPage<Post>> paginateAfter({
    Object? cursor,
    int limit = 20,
    bool ascending = true,
  }) => _query.paginateAfter(
    key: $postFields.id,
    keyOf: (entity) => entity.id,
    cursor: cursor,
    limit: limit,
    ascending: ascending,
  );

  Future<List<Post>> toList() => _query.toList();

  Future<Post?> firstOrNull() => _query.firstOrNull();

  Future<Post> first() => _query.first();

  Future<int> count() => _query.count();

  Future<bool> exists() => _query.exists();

  Future<int> delete() => _query.delete();

  Future<int> update(List<Assignment> Function($PostFields) assignments) =>
      _query.update(assignments($postFields));
}

final class Posts {
  const Posts._();

  static final EntityRepository<Post> _repository = EntityRepository($PostMeta);

  static final RelationRef<Post, User, $UserFields> author = RelationRef(
    parent: $PostMeta,
    target: $UserMeta,
    fields: $userFields,
    kind: RelationKind.belongsTo,
    property: 'author',
    localKey: 'id',
    foreignKey: 'author_id',
    localValue: (entity) => entity.authorId,
    targetValue: (entity) => entity.id,
  );

  static PostQuery query() =>
      PostQuery(EntityQuery<Post>(OrmContext.session, $PostMeta));

  static PostQuery where(Predicate Function($PostFields) predicate) =>
      query().where(predicate);

  static Future<Post?> findByPk(Object id) => _repository.findByPk(id);

  static Future<Post> insert(PostInsert values) => _repository.insert(values);

  static Future<List<Post>> insertMany(List<PostInsert> values) =>
      _repository.insertMany(values);

  static Future<Post?> upsert(
    PostInsert values, {
    required List<String> conflictColumns,
    List<String> updateColumns = const [],
    bool updateAll = false,
  }) => _repository.upsert(
    values,
    conflictColumns: conflictColumns,
    updateColumns: updateColumns,
    updateAll: updateAll,
  );

  static ProjectedQuery<Post, $PostFields> select(
    List<Selection> Function($PostFields) selections,
  ) => query().select(selections);

  static Future<Page<Post>> paginate({int page = 1, int pageSize = 20}) =>
      query().paginate(page: page, pageSize: pageSize);

  static Future<CursorPage<Post>> paginateAfter({
    Object? cursor,
    int limit = 20,
    bool ascending = true,
  }) =>
      query().paginateAfter(cursor: cursor, limit: limit, ascending: ascending);

  static Future<int> count() => query().count();

  static Future<int> nextId() => OrmContext.session.ids.nextId();
}
