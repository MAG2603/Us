import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Model profil pengguna aplikasi Us (`users/{uid}`).
class UserProfile {
  final String uid;
  final String email;
  final String displayName;
  final String? avatarUrl; // Foto profil kustom atau URL avatar
  final String? birthday; // YYYY-MM-DD
  final String? gender; // 'pria' / 'wanita'
  final String? activeCoupleId;
  final String? partnerUid;
  final bool emailVerified;
  final DateTime createdAt;
  final DateTime updatedAt;

  const UserProfile({
    required this.uid,
    required this.email,
    required this.displayName,
    this.avatarUrl,
    this.birthday,
    this.gender,
    this.activeCoupleId,
    this.partnerUid,
    this.emailVerified = false,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Mengembalikan true jika pengguna adalah pria (warna Biru), false jika wanita (warna Pink).
  bool get isMale {
    if (gender == 'pria') return true;
    if (gender == 'wanita') return false;
    final lower = displayName.toLowerCase();
    final emailLower = email.toLowerCase();
    if (lower.contains('desy') ||
        lower.contains('dewi') ||
        lower.contains('putri') ||
        lower.contains('anisa') ||
        lower.contains('ayu') ||
        lower.contains('bella') ||
        lower.contains('siti') ||
        lower.contains('sarah') ||
        lower.contains('dian') ||
        lower.contains('nur') ||
        emailLower.contains('desy')) {
      return false; // Wanita -> Pink
    }
    return true; // Default Pria -> Biru
  }

  UserProfile copyWith({
    String? displayName,
    String? avatarUrl,
    bool clearAvatar = false,
    String? birthday,
    String? gender,
    String? activeCoupleId,
    bool clearActiveCouple = false,
    String? partnerUid,
    bool clearPartnerUid = false,
    bool? emailVerified,
    DateTime? updatedAt,
  }) {
    return UserProfile(
      uid: uid,
      email: email,
      displayName: displayName ?? this.displayName,
      avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
      birthday: birthday ?? this.birthday,
      gender: gender ?? this.gender,
      activeCoupleId: clearActiveCouple
          ? null
          : (activeCoupleId ?? this.activeCoupleId),
      partnerUid: clearPartnerUid ? null : (partnerUid ?? this.partnerUid),
      emailVerified: emailVerified ?? this.emailVerified,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'email': email,
      'displayName': displayName,
      'avatarUrl': avatarUrl,
      'birthday': birthday,
      if (gender != null) 'gender': gender,
      'activeCoupleId': activeCoupleId,
      'partnerUid': partnerUid,
      'emailVerified': emailVerified,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      uid: map['uid'] as String,
      email: map['email'] as String? ?? '',
      displayName: map['displayName'] as String? ?? 'Anggota',
      avatarUrl: map['avatarUrl'] as String?,
      birthday: map['birthday'] as String?,
      gender: map['gender'] as String?,
      activeCoupleId: map['activeCoupleId'] as String?,
      partnerUid: map['partnerUid'] as String?,
      emailVerified: map['emailVerified'] as bool? ?? false,
      createdAt: _parseDate(map['createdAt']),
      updatedAt: _parseDate(map['updatedAt']),
    );
  }

  static DateTime _parseDate(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
    // Mendukung Firestore Timestamp secara dinamis
    try {
      return (value as dynamic).toDate() as DateTime;
    } catch (_) {
      return DateTime.now();
    }
  }
}

/// Model ruang pasangan (`couples/{coupleId}`).
/// Memiliki batasan ketat maksimal 2 anggota aktif.
class CoupleSpace {
  final String coupleId;
  final List<String> memberUids;
  final Map<String, String> memberNames;
  final Map<String, String> memberAvatars;
  final String status; // 'pending', 'active', 'disconnected'
  /// Tanggal mulai hubungan (YYYY-MM-DD). Bisa kosong sampai pasangan mengaturnya
  /// setelah ruang bersama aktif.
  final String? relationshipStartDate;
  final String timezone; // 'Asia/Jakarta'
  final int savingsBalanceIdr;
  final String? savingsGoalTitle;
  final int? savingsGoalTargetIdr;
  final String? lastTransactionId;
  final DateTime createdAt;
  final DateTime updatedAt;

  const CoupleSpace({
    required this.coupleId,
    required this.memberUids,
    required this.memberNames,
    this.memberAvatars = const {},
    required this.status,
    this.relationshipStartDate,
    this.timezone = 'Asia/Jakarta',
    required this.savingsBalanceIdr,
    this.savingsGoalTitle,
    this.savingsGoalTargetIdr,
    this.lastTransactionId,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isFull => memberUids.length >= 2;
  bool get hasRelationshipStartDate =>
      relationshipStartDate != null && relationshipStartDate!.isNotEmpty;
  bool get isActive => status == 'active' && memberUids.length == 2;

  String? partnerUidOf(String myUid) {
    for (final id in memberUids) {
      if (id != myUid) return id;
    }
    return null;
  }

  String partnerNameOf(String myUid) {
    final pUid = partnerUidOf(myUid);
    if (pUid == null) return 'Menunggu Pasangan';
    return memberNames[pUid] ?? 'Pasangan';
  }

  String? partnerAvatarOf(String myUid) {
    final pUid = partnerUidOf(myUid);
    if (pUid == null) return null;
    return memberAvatars[pUid];
  }

  String? myAvatarOf(String myUid) {
    return memberAvatars[myUid];
  }

  CoupleSpace copyWith({
    List<String>? memberUids,
    Map<String, String>? memberNames,
    Map<String, String>? memberAvatars,
    String? status,
    String? relationshipStartDate,
    String? timezone,
    int? savingsBalanceIdr,
    String? savingsGoalTitle,
    int? savingsGoalTargetIdr,
    String? lastTransactionId,
    DateTime? updatedAt,
  }) {
    return CoupleSpace(
      coupleId: coupleId,
      memberUids: memberUids ?? this.memberUids,
      memberNames: memberNames ?? this.memberNames,
      memberAvatars: memberAvatars ?? this.memberAvatars,
      status: status ?? this.status,
      relationshipStartDate:
          relationshipStartDate ?? this.relationshipStartDate,
      timezone: timezone ?? this.timezone,
      savingsBalanceIdr: savingsBalanceIdr ?? this.savingsBalanceIdr,
      savingsGoalTitle: savingsGoalTitle ?? this.savingsGoalTitle,
      savingsGoalTargetIdr: savingsGoalTargetIdr ?? this.savingsGoalTargetIdr,
      lastTransactionId: lastTransactionId ?? this.lastTransactionId,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'coupleId': coupleId,
      'memberUids': memberUids,
      'memberNames': memberNames,
      'memberAvatars': memberAvatars,
      'status': status,
      'relationshipStartDate': relationshipStartDate,
      'timezone': timezone,
      'savingsBalanceIdr': savingsBalanceIdr,
      'savingsGoalTitle': savingsGoalTitle,
      'savingsGoalTargetIdr': savingsGoalTargetIdr,
      'lastTransactionId': lastTransactionId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory CoupleSpace.fromMap(Map<String, dynamic> map) {
    final rawMembers = (map['memberUids'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    final rawNames = <String, String>{};
    if (map['memberNames'] is Map) {
      (map['memberNames'] as Map).forEach((k, v) {
        rawNames[k.toString()] = v.toString();
      });
    }
    final rawAvatars = <String, String>{};
    if (map['memberAvatars'] is Map) {
      (map['memberAvatars'] as Map).forEach((k, v) {
        if (v != null) rawAvatars[k.toString()] = v.toString();
      });
    }

    return CoupleSpace(
      coupleId: map['coupleId'] as String,
      memberUids: rawMembers,
      memberNames: rawNames,
      memberAvatars: rawAvatars,
      status: map['status'] as String? ?? 'pending',
      relationshipStartDate:
          (map['relationshipStartDate'] as String?)?.isNotEmpty == true
          ? map['relationshipStartDate'] as String
          : null,
      timezone: map['timezone'] as String? ?? 'Asia/Jakarta',
      savingsBalanceIdr: (map['savingsBalanceIdr'] as num?)?.toInt() ?? 0,
      savingsGoalTitle: map['savingsGoalTitle'] as String?,
      savingsGoalTargetIdr: (map['savingsGoalTargetIdr'] as num?)?.toInt(),
      lastTransactionId: map['lastTransactionId'] as String?,
      createdAt: UserProfile._parseDate(map['createdAt']),
      updatedAt: UserProfile._parseDate(map['updatedAt']),
    );
  }
}

/// Model undangan sekali pakai (`invites/{inviteCodeHash}`).
class CoupleInvitation {
  final String inviteCodeHash;
  final String? rawCodeForCreatorOnly;
  final String coupleId;
  final String creatorUid;
  final String creatorName;
  final String status; // 'pending', 'accepted', 'revoked'
  final DateTime expiresAt;
  final DateTime createdAt;
  final String? acceptedByUid;

  const CoupleInvitation({
    required this.inviteCodeHash,
    this.rawCodeForCreatorOnly,
    required this.coupleId,
    required this.creatorUid,
    required this.creatorName,
    required this.status,
    required this.expiresAt,
    required this.createdAt,
    this.acceptedByUid,
  });

  bool isExpired({DateTime? now}) {
    final current = now ?? DateTime.now();
    return current.isAfter(expiresAt);
  }

  /// Menghitung SHA-256 hash dari kode undangan (normalisasi huruf kapital & hapus spasi/tanda hubung).
  static String hashInviteCode(String rawCode) {
    final normalized = rawCode
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final bytes = utf8.encode(normalized);
    return sha256.convert(bytes).toString();
  }

  Map<String, dynamic> toMap() {
    return {
      'inviteCodeHash': inviteCodeHash,
      'coupleId': coupleId,
      'creatorUid': creatorUid,
      'creatorName': creatorName,
      'status': status,
      'expiresAt': expiresAt.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
      'acceptedByUid': acceptedByUid,
    };
  }

  factory CoupleInvitation.fromMap(
    Map<String, dynamic> map, {
    String? rawCode,
  }) {
    return CoupleInvitation(
      inviteCodeHash: map['inviteCodeHash'] as String,
      rawCodeForCreatorOnly: rawCode,
      coupleId: map['coupleId'] as String,
      creatorUid: map['creatorUid'] as String,
      creatorName: map['creatorName'] as String? ?? 'Pasangan',
      status: map['status'] as String? ?? 'pending',
      expiresAt: UserProfile._parseDate(map['expiresAt']),
      createdAt: UserProfile._parseDate(map['createdAt']),
      acceptedByUid: map['acceptedByUid'] as String?,
    );
  }
}
