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
    ColumnMeta(
      name: 'deleted_at',
      property: 'deletedAt',
      type: ColumnType.timestamptz,
      nullable: true,
      softDelete: true,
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
    IndexMeta(
      columns: ['display_name'],
      name: 'users_display_name',
      method: IndexMethod.btree,
    ),
  ],
  fromRow: (row) => User(
    id: row.getInt('id'),
    email: row.getString('email'),
    displayName: row.getString('display_name'),
    role: Role.values.byName(row.getString('role')),
    createdAt: row.getDateTime('created_at'),
    updatedAt: row.getDateTime('updated_at'),
    version: row.getInt('version'),
    deletedAt: row.getDateTimeOrNull('deleted_at'),
  ),
  applyRelations: (entity, relations) => User(
    id: entity.id,
    email: entity.email,
    displayName: entity.displayName,
    role: entity.role,
    createdAt: entity.createdAt,
    updatedAt: entity.updatedAt,
    version: entity.version,
    deletedAt: entity.deletedAt,
    posts: (relations['posts'] as List<Post>?) ?? entity.posts,
  ),
);

final $UserFields $userFields = $UserFields($UserMeta);

final class $UserFields implements EntityFields<$UserFields> {
  $UserFields(this.meta, {this.qualifier})
    : id = Field(meta.column('id'), qualifier: qualifier),
      email = Field(meta.column('email'), qualifier: qualifier),
      displayName = Field(meta.column('display_name'), qualifier: qualifier),
      role = Field(meta.column('role'), qualifier: qualifier),
      createdAt = Field(meta.column('created_at'), qualifier: qualifier),
      updatedAt = Field(meta.column('updated_at'), qualifier: qualifier),
      version = Field(meta.column('version'), qualifier: qualifier),
      deletedAt = Field(meta.column('deleted_at'), qualifier: qualifier);
  @override
  final EntityMeta<User> meta;

  @override
  final String? qualifier;

  @override
  $UserFields withQualifier(String? qualifier) =>
      $UserFields(meta, qualifier: qualifier);

  @override
  Map<String, String> get columnNames => const {
    'id': 'id',
    'email': 'email',
    'displayName': 'display_name',
    'role': 'role',
    'createdAt': 'created_at',
    'updatedAt': 'updated_at',
    'version': 'version',
    'deletedAt': 'deleted_at',
  };

  final Field<int> id;
  final Field<String> email;
  final Field<String> displayName;
  final Field<Role> role;
  final Field<DateTime> createdAt;
  final Field<DateTime> updatedAt;
  final Field<int> version;
  final Field<DateTime?> deletedAt;
}

final class UserInsert implements InsertValues {
  const UserInsert({
    required this.email,
    required this.displayName,
    required this.role,
    this.deletedAt,
  });
  final String email;
  final String displayName;
  final Role role;
  final DateTime? deletedAt;

  @override
  Map<String, Object?> toColumnValues() => {
    'email': email,
    'display_name': displayName,
    'role': role.name,
    if (deletedAt != null) 'deleted_at': deletedAt,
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

  UserQuery join<R, F>(
    RelationRef<User, R, F> relation, {
    JoinType type = JoinType.inner,
    String? alias,
    Predicate Function(F fields)? on,
    Predicate Function(F fields)? where,
    bool withDeleted = false,
  }) => UserQuery(
    _query.join(
      relation,
      type: type,
      alias: alias,
      on: on,
      where: where,
      withDeleted: withDeleted,
    ),
  );

  UserQuery alias(String alias) => UserQuery(_query.alias(alias));

  UserQuery distinct() => UserQuery(_query.distinct());

  UserQuery distinctOn(List<Field<Object?>> Function($UserFields) fields) =>
      UserQuery(_query.distinctOn(fields($userFields)));

  UserQuery whereExists(SubquerySource subquery) =>
      UserQuery(_query.whereExists(subquery));

  UserQuery whereNotExists(SubquerySource subquery) =>
      UserQuery(_query.whereNotExists(subquery));

  UserQuery whereAny(Iterable<Predicate Function($UserFields)> predicates) =>
      UserQuery(
        _query.whereAny([
          for (final predicate in predicates) predicate($userFields),
        ]),
      );

  UserQuery whereIf(
    bool condition,
    Predicate Function($UserFields) predicate,
  ) => UserQuery(_query.whereIf(condition, predicate($userFields)));

  F joinFields<R, F>(RelationRef<User, R, F> relation, {String? alias}) =>
      _query.fields(relation, alias: alias);

  ProjectedQuery<User, $UserFields> selectJoin<R, F>(
    RelationRef<User, R, F> relation,
    List<Selection> Function($UserFields base, F joined) selections, {
    String? alias,
  }) => _query.projectWith(
    $userFields,
    relation,
    alias: alias,
    selections: selections,
  );

  ProjectedQuery<User, $UserFields> select(
    List<Selection> Function($UserFields) selections,
  ) => _query.select<$UserFields>(selections);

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

  String toSql() => _query.toSql();

  Future<bool> exists() => _query.exists();

  Future<int> softDelete() => _query.softDelete();

  Future<int> restore() => _query.restore();

  Future<int> forceDelete() => _query.forceDelete();

  Future<int> delete() => _query.delete();

  UserQuery withCte(String name, CteSource subquery) =>
      UserQuery(_query.withCte(name, subquery));

  UserQuery withCount<R, F>(RelationRef<User, R, F> relation, {String? as}) =>
      UserQuery(_query.withCount(relation, as: as));

  Future<Map<User, Map<String, int>>> toCounts() => _query.toCounts();

  UserQuery union(
    SubquerySource other, {
    SetOperator operator = SetOperator.union,
  }) => UserQuery(_query.union(other, operator: operator));

  Future<int> update(
    List<Assignment> Function($UserFields) assignments, {
    Object? expectedVersion,
  }) =>
      _query.update(assignments($userFields), expectedVersion: expectedVersion);
}

final class Users {
  const Users._();

  static final EntityRepository<User> _repository = EntityRepository($UserMeta);

  static String toSql(Predicate Function($UserFields) predicate) =>
      where(predicate).toSql();
  static final RelationRef<User, Post, $PostFields> posts =
      RelationRef<User, Post, $PostFields>(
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

  static UserQuery query() => UserQuery(_query());

  static EntityQuery<User> _query() => EntityQuery<User>(
    OrmContext.session,
    $UserMeta,
    fieldsSetter: (fields) => fields($UserFields($UserMeta)),
  );

  static UserQuery where(Predicate Function($UserFields) predicate) =>
      query().where(predicate);

  static UserQuery join<R, F>(
    RelationRef<User, R, F> relation, {
    JoinType type = JoinType.inner,
    String? alias,
    Predicate Function(F fields)? on,
    Predicate Function(F fields)? where,
    bool withDeleted = false,
  }) => query().join(
    relation,
    type: type,
    alias: alias,
    on: on,
    where: where,
    withDeleted: withDeleted,
  );

  static UserQuery alias(String alias) => query().alias(alias);

  static UserQuery distinct() => query().distinct();

  static ProjectedQuery<User, $UserFields> selectJoin<R, F>(
    RelationRef<User, R, F> relation,
    List<Selection> Function($UserFields base, F joined) selections, {
    JoinType type = JoinType.inner,
    String? alias,
    Predicate Function(F fields)? on,
    Predicate Function(F fields)? where,
    bool withDeleted = false,
  }) => query()
      .join(
        relation,
        type: type,
        alias: alias,
        on: on,
        where: where,
        withDeleted: withDeleted,
      )
      .selectJoin(relation, selections, alias: alias);

  static Future<User?> findByPk(Object id) => _repository.findByPk(id);

  static Future<User> insert(UserInsert values) => _repository.insert(values);

  static Future<List<User>> insertMany(
    List<UserInsert> values, {
    int maxParameters = 30000,
  }) => _repository.insertMany(values, maxParameters: maxParameters);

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

  static Future<List<User>> upsertMany(
    List<UserInsert> values, {
    required List<String> conflictColumns,
    List<String> updateColumns = const [],
    bool updateAll = false,
    int maxParameters = 30000,
  }) => _repository.upsertMany(
    values,
    conflictColumns: conflictColumns,
    updateColumns: updateColumns,
    updateAll: updateAll,
    maxParameters: maxParameters,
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

final class $PostFields implements EntityFields<$PostFields> {
  $PostFields(this.meta, {this.qualifier})
    : id = Field(meta.column('id'), qualifier: qualifier),
      authorId = Field(meta.column('author_id'), qualifier: qualifier),
      title = Field(meta.column('title'), qualifier: qualifier),
      body = Field(meta.column('body'), qualifier: qualifier),
      published = Field(meta.column('published'), qualifier: qualifier),
      createdAt = Field(meta.column('created_at'), qualifier: qualifier);
  @override
  final EntityMeta<Post> meta;

  @override
  final String? qualifier;

  @override
  $PostFields withQualifier(String? qualifier) =>
      $PostFields(meta, qualifier: qualifier);

  @override
  Map<String, String> get columnNames => const {
    'id': 'id',
    'authorId': 'author_id',
    'title': 'title',
    'body': 'body',
    'published': 'published',
    'createdAt': 'created_at',
  };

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

  PostQuery join<R, F>(
    RelationRef<Post, R, F> relation, {
    JoinType type = JoinType.inner,
    String? alias,
    Predicate Function(F fields)? on,
    Predicate Function(F fields)? where,
    bool withDeleted = false,
  }) => PostQuery(
    _query.join(
      relation,
      type: type,
      alias: alias,
      on: on,
      where: where,
      withDeleted: withDeleted,
    ),
  );

  PostQuery alias(String alias) => PostQuery(_query.alias(alias));

  PostQuery distinct() => PostQuery(_query.distinct());

  PostQuery distinctOn(List<Field<Object?>> Function($PostFields) fields) =>
      PostQuery(_query.distinctOn(fields($postFields)));

  PostQuery whereExists(SubquerySource subquery) =>
      PostQuery(_query.whereExists(subquery));

  PostQuery whereNotExists(SubquerySource subquery) =>
      PostQuery(_query.whereNotExists(subquery));

  PostQuery whereAny(Iterable<Predicate Function($PostFields)> predicates) =>
      PostQuery(
        _query.whereAny([
          for (final predicate in predicates) predicate($postFields),
        ]),
      );

  PostQuery whereIf(
    bool condition,
    Predicate Function($PostFields) predicate,
  ) => PostQuery(_query.whereIf(condition, predicate($postFields)));

  F joinFields<R, F>(RelationRef<Post, R, F> relation, {String? alias}) =>
      _query.fields(relation, alias: alias);

  ProjectedQuery<Post, $PostFields> selectJoin<R, F>(
    RelationRef<Post, R, F> relation,
    List<Selection> Function($PostFields base, F joined) selections, {
    String? alias,
  }) => _query.projectWith(
    $postFields,
    relation,
    alias: alias,
    selections: selections,
  );

  ProjectedQuery<Post, $PostFields> select(
    List<Selection> Function($PostFields) selections,
  ) => _query.select<$PostFields>(selections);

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

  String toSql() => _query.toSql();

  Future<bool> exists() => _query.exists();

  Future<int> softDelete() => _query.softDelete();

  Future<int> restore() => _query.restore();

  Future<int> forceDelete() => _query.forceDelete();

  Future<int> delete() => _query.delete();

  PostQuery withCte(String name, CteSource subquery) =>
      PostQuery(_query.withCte(name, subquery));

  PostQuery withCount<R, F>(RelationRef<Post, R, F> relation, {String? as}) =>
      PostQuery(_query.withCount(relation, as: as));

  Future<Map<Post, Map<String, int>>> toCounts() => _query.toCounts();

  PostQuery union(
    SubquerySource other, {
    SetOperator operator = SetOperator.union,
  }) => PostQuery(_query.union(other, operator: operator));

  Future<int> update(
    List<Assignment> Function($PostFields) assignments, {
    Object? expectedVersion,
  }) =>
      _query.update(assignments($postFields), expectedVersion: expectedVersion);
}

final class Posts {
  const Posts._();

  static final EntityRepository<Post> _repository = EntityRepository($PostMeta);

  static String toSql(Predicate Function($PostFields) predicate) =>
      where(predicate).toSql();
  static final RelationRef<Post, User, $UserFields> author =
      RelationRef<Post, User, $UserFields>(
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

  static PostQuery query() => PostQuery(_query());

  static EntityQuery<Post> _query() => EntityQuery<Post>(
    OrmContext.session,
    $PostMeta,
    fieldsSetter: (fields) => fields($PostFields($PostMeta)),
  );

  static PostQuery where(Predicate Function($PostFields) predicate) =>
      query().where(predicate);

  static PostQuery join<R, F>(
    RelationRef<Post, R, F> relation, {
    JoinType type = JoinType.inner,
    String? alias,
    Predicate Function(F fields)? on,
    Predicate Function(F fields)? where,
    bool withDeleted = false,
  }) => query().join(
    relation,
    type: type,
    alias: alias,
    on: on,
    where: where,
    withDeleted: withDeleted,
  );

  static PostQuery alias(String alias) => query().alias(alias);

  static PostQuery distinct() => query().distinct();

  static ProjectedQuery<Post, $PostFields> selectJoin<R, F>(
    RelationRef<Post, R, F> relation,
    List<Selection> Function($PostFields base, F joined) selections, {
    JoinType type = JoinType.inner,
    String? alias,
    Predicate Function(F fields)? on,
    Predicate Function(F fields)? where,
    bool withDeleted = false,
  }) => query()
      .join(
        relation,
        type: type,
        alias: alias,
        on: on,
        where: where,
        withDeleted: withDeleted,
      )
      .selectJoin(relation, selections, alias: alias);

  static Future<Post?> findByPk(Object id) => _repository.findByPk(id);

  static Future<Post> insert(PostInsert values) => _repository.insert(values);

  static Future<List<Post>> insertMany(
    List<PostInsert> values, {
    int maxParameters = 30000,
  }) => _repository.insertMany(values, maxParameters: maxParameters);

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

  static Future<List<Post>> upsertMany(
    List<PostInsert> values, {
    required List<String> conflictColumns,
    List<String> updateColumns = const [],
    bool updateAll = false,
    int maxParameters = 30000,
  }) => _repository.upsertMany(
    values,
    conflictColumns: conflictColumns,
    updateColumns: updateColumns,
    updateAll: updateAll,
    maxParameters: maxParameters,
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
