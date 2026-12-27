class UserProfilePublic {
  final String userId;
  final String username;
  final String? nickname;
  final String? avatar;
  final DateTime? createdAt;
  final int historyTasksCount;
  final int completedInspectionsCount;
  final int successfulDealsCount;

  UserProfilePublic({
    required this.userId,
    required this.username,
    this.nickname,
    this.avatar,
    this.createdAt,
    this.historyTasksCount = 0,
    this.completedInspectionsCount = 0,
    this.successfulDealsCount = 0,
  });

  factory UserProfilePublic.fromJson(Map<String, dynamic> json) {
    return UserProfilePublic(
      userId: json['user_id'] ?? '',
      username: json['username'] ?? '',
      nickname: json['nickname'],
      avatar: json['avatar'],
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      historyTasksCount: json['history_tasks_count'] ?? 0,
      completedInspectionsCount: json['completed_inspections_count'] ?? 0,
      successfulDealsCount: json['successful_deals_count'] ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'user_id': userId,
      'username': username,
      'nickname': nickname,
      'avatar': avatar,
      'created_at': createdAt?.toIso8601String(),
      'history_tasks_count': historyTasksCount,
      'completed_inspections_count': completedInspectionsCount,
      'successful_deals_count': successfulDealsCount,
    };
  }
}
