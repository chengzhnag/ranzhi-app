import '../../../core/storage/secure_store.dart';

/// 首页模块排序：记住用户调整后的展示顺序。
///
/// 只存模块 id 列表（逗号分隔），标题、图标、统计数字仍由首页按 id 生成；
/// 读取时会自动剔除未知项、补齐缺失项，以后新增模块也不会打乱已排好的顺序。
class HomeOrderStore {
  HomeOrderStore._();

  static final HomeOrderStore instance = HomeOrderStore._();

  /// 默认顺序，与首页 4 行 × 2 列的初始布局一致。
  static const List<String> defaultOrder = <String>[
    'moments',
    'guides',
    'cast',
    'vault',
    'file_share',
    'photo_collage',
    'score',
    'moments_cloud',
    'dida_diary',
    'loan_ledger',
    'harmony_ledger',
    'aura_notify',
  ];

  List<String> _order = List<String>.from(defaultOrder);
  bool _loaded = false;

  bool get loaded => _loaded;
  List<String> get order => List<String>.unmodifiable(_order);

  /// 把任意存储值规整为合法顺序：去重、去未知、补齐缺失。
  List<String> normalize(Iterable<String>? saved) {
    final result = <String>[];
    for (final id in saved ?? const <String>[]) {
      if (defaultOrder.contains(id) && !result.contains(id)) {
        result.add(id);
      }
    }
    for (final id in defaultOrder) {
      if (!result.contains(id)) result.add(id);
    }
    return result;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    try {
      final raw = await SecureStore.readHomeOrder();
      _order = normalize(raw?.split(','));
    } catch (_) {
      _order = List<String>.from(defaultOrder);
    }
    _loaded = true;
  }

  Future<void> saveOrder(List<String> order) async {
    _order = normalize(order);
    _loaded = true;
    try {
      await SecureStore.saveHomeOrder(_order.join(','));
    } catch (_) {
      // 存储失败时内存顺序仍生效，不影响本次使用。
    }
  }

  Future<void> reset() => saveOrder(defaultOrder);
}
