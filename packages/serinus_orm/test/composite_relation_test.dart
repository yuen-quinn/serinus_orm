import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

final class TenantMember {
  const TenantMember({
    required this.tenantId,
    required this.userId,
    required this.role,
    this.profile,
    this.memberships = const [],
  });

  final int tenantId;
  final int userId;
  final String role;
  final TenantProfile? profile;
  final List<TenantMembership> memberships;

  TenantMember withRelations({
    TenantProfile? profile,
    List<TenantMembership>? memberships,
  }) => TenantMember(
    tenantId: tenantId,
    userId: userId,
    role: role,
    profile: profile ?? this.profile,
    memberships: memberships ?? this.memberships,
  );
}

final class TenantProfile {
  const TenantProfile({required this.tenantId, required this.userId});

  final int tenantId;
  final int userId;
}

final class TenantMembership {
  const TenantMembership({
    required this.tenantId,
    required this.userId,
    required this.team,
  });

  final int tenantId;
  final int userId;
  final String team;
}

const _row = [
  ColumnMeta(
    name: 'tenant_id',
    property: 'tenantId',
    type: ColumnType.bigint,
    primaryKey: true,
  ),
  ColumnMeta(
    name: 'user_id',
    property: 'userId',
    type: ColumnType.bigint,
    primaryKey: true,
  ),
];

final tenantMemberMeta = EntityMeta<TenantMember>(
  type: TenantMember,
  table: 'tenant_members',
  columns: const [
    ..._row,
    ColumnMeta(name: 'role', property: 'role', type: ColumnType.text),
  ],
  fromRow: (row) => TenantMember(
    tenantId: row.getInt('tenant_id'),
    userId: row.getInt('user_id'),
    role: row.getString('role'),
  ),
  applyRelations: (member, relations) => member.withRelations(
    profile: relations['profile'] as TenantProfile?,
    memberships: (relations['memberships'] as List?)?.cast<TenantMembership>(),
  ),
);

final tenantProfileMeta = EntityMeta<TenantProfile>(
  type: TenantProfile,
  table: 'tenant_profiles',
  columns: _row,
  fromRow: (row) => TenantProfile(
    tenantId: row.getInt('tenant_id'),
    userId: row.getInt('user_id'),
  ),
);

final tenantMembershipMeta = EntityMeta<TenantMembership>(
  type: TenantMembership,
  table: 'tenant_memberships',
  columns: const [
    ColumnMeta(
      name: 'id',
      property: 'id',
      type: ColumnType.bigint,
      primaryKey: true,
    ),
    ..._row,
    ColumnMeta(name: 'team', property: 'team', type: ColumnType.text),
  ],
  fromRow: (row) => TenantMembership(
    tenantId: row.getInt('tenant_id'),
    userId: row.getInt('user_id'),
    team: row.getString('team'),
  ),
);

final memberProfile = RelationRef<TenantMember, TenantProfile, void>(
  parent: tenantMemberMeta,
  target: tenantProfileMeta,
  fields: null,
  kind: RelationKind.hasOne,
  property: 'profile',
  localKey: 'tenant_id',
  foreignKey: 'tenant_id',
  localValue: (member) => member.tenantId,
  targetValue: (profile) => profile.tenantId,
);

final memberMemberships = RelationRef<TenantMember, TenantMembership, void>(
  parent: tenantMemberMeta,
  target: tenantMembershipMeta,
  fields: null,
  kind: RelationKind.hasMany,
  property: 'memberships',
  localKey: 'tenant_id',
  foreignKey: 'tenant_id',
  localValue: (member) => member.tenantId,
  targetValue: (membership) => membership.tenantId,
);

void main() {
  tearDown(OrmContext.clearDefault);

  test('composite hasMany join emits one predicate per key pair', () async {
    final session = FakeSession();
    OrmContext.setDefault(session);

    await EntityQuery<TenantMember>(
      session,
      tenantMemberMeta,
    ).join(memberMemberships).toList();

    expect(
      session.lastSql,
      contains(
        'ON "tenant_members"."tenant_id" = "tenant_memberships"."tenant_id"',
      ),
    );
  });

  test('composite hasOne join emits one predicate per key pair', () async {
    final session = FakeSession();
    OrmContext.setDefault(session);

    await EntityQuery<TenantMember>(
      session,
      tenantMemberMeta,
    ).join(memberProfile).toList();

    expect(
      session.lastSql,
      contains(
        'ON "tenant_members"."tenant_id" = "tenant_profiles"."tenant_id"',
      ),
    );
  });

  test('relationship loading chunks large parent sets', () async {
    final session = FakeSession();
    session.result = const DbResult(rows: [], affectedRows: 0);
    OrmContext.setDefault(session);

    final members = [
      for (var i = 0; i < 1200; i++)
        TenantMember(tenantId: i, userId: i, role: 'member'),
    ];

    await memberMemberships.load(session, members);

    // 1200 distinct ids, 500 keys per statement.
    expect(session.calls, hasLength(3));
    expect(
      session.calls.every((call) => call.parameters.length <= 500),
      isTrue,
    );
    expect(session.calls.first.parameters, hasLength(500));
  });
}
