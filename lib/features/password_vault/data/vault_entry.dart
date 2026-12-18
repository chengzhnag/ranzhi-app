/// 密码条目实体：一条账号密码记录。
/// 字段对应数据库表 vault_entries 的列。
class VaultEntry {
  final int? id;
  final String title; // 标题，如 "微信"、"邮箱"
  final String username; // 账号
  final String password; // 密码（在加密数据库里，落盘已是密文）
  final String category; // 分类：社交/邮箱/金融/其他
  final String note; // 备注
  final int createdAt; // 创建时间戳（毫秒）
  final int updatedAt; // 修改时间戳（毫秒）

  const VaultEntry({
    this.id,
    required this.title,
    required this.username,
    required this.password,
    this.category = '其他',
    this.note = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// 从数据库行（Map）转成对象。
  factory VaultEntry.fromMap(Map<String, dynamic> map) {
    return VaultEntry(
      id: map['id'] as int?,
      title: map['title'] as String,
      username: map['username'] as String? ?? '',
      password: map['password'] as String,
      category: map['category'] as String? ?? '其他',
      note: map['note'] as String? ?? '',
      createdAt: map['created_at'] as int,
      updatedAt: map['updated_at'] as int,
    );
  }

  /// 从对象转成数据库行（Map）。id 为空时插入会自动生成。
  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'title': title,
      'username': username,
      'password': password,
      'category': category,
      'note': note,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  /// 复制并修改部分字段，用于编辑页保存。
  VaultEntry copyWith({
    int? id,
    String? title,
    String? username,
    String? password,
    String? category,
    String? note,
    int? createdAt,
    int? updatedAt,
  }) {
    return VaultEntry(
      id: id ?? this.id,
      title: title ?? this.title,
      username: username ?? this.username,
      password: password ?? this.password,
      category: category ?? this.category,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// 预设分类，供新建/编辑页下拉选择。
const List<String> kCategories = <String>[
  '社交',
  '邮箱',
  '金融',
  '购物',
  '工作',
  '其他',
];
