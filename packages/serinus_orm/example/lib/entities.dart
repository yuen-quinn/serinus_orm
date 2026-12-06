import 'package:serinus_orm/serinus_orm.dart';

part 'entities.g.dart';

enum Role { admin, user }

@Table('users')
@Index(['email'], unique: true)
@Index(['displayName'], name: 'users_display_name')
class User {
  @SnowflakeId()
  final int id;

  @Column(length: 255, unique: true)
  final String email;

  @Column(name: 'display_name')
  final String displayName;

  final Role role;

  @HasMany()
  final List<Post> posts;

  @CreatedAt()
  final DateTime createdAt;

  @UpdatedAt()
  final DateTime updatedAt;

  @Version()
  final int version;

  @SoftDelete()
  final DateTime? deletedAt;

  User({
    required this.id,
    required this.email,
    required this.displayName,
    this.role = Role.user,
    this.posts = const [],
    required this.createdAt,
    required this.updatedAt,
    required this.version,
    this.deletedAt,
  });
}

@Table('posts')
class Post {
  @SnowflakeId()
  final int id;

  @Column(name: 'author_id')
  final int authorId;

  final String title;

  @Column()
  final String? body;

  final bool published;

  @CreatedAt()
  final DateTime createdAt;

  @BelongsTo(foreignKey: 'author_id')
  final User? author;

  Post({
    required this.id,
    required this.authorId,
    required this.title,
    this.body,
    this.published = false,
    required this.createdAt,
    this.author,
  });
}
