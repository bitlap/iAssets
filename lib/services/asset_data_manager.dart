import '../../models/asset_account.dart';
import '../../models/asset_category.dart';

import '../../services/icloud_storage.dart';
import '../../services/settings_service.dart';

class AssetDataManager {
  static Future<(List<AssetBase>, List<AssetCategory>)> loadCategoryState({
    bool renewDeposits = true,
  }) async {
    await IcloudStorage.loadSettings();
    final results = await Future.wait([
      IcloudStorage.loadAssets(renewDeposits: renewDeposits),
      SettingsService.getAssetCategories(),
    ]);
    final assets = results[0] as List<AssetBase>;
    final saved = results[1] as List<Map<String, dynamic>>;
    final byId = <String, AssetCategory>{
      for (final category in AssetCategory.builtIns) category.id: category,
    };
    for (final raw in saved) {
      final category = AssetCategory.fromJson(raw);
      if (category == null) continue;
      final builtIn = byId[category.id];
      byId[category.id] = builtIn != null && builtIn.isBuiltIn
          ? AssetCategory(
              id: builtIn.id,
              calculationType: builtIn.calculationType,
              labelKey: builtIn.labelKey,
              // 保留旧版别名元数据，避免仅加载或保存分类就生成改名记录。
              // 展示与改名权限均不再使用默认分类的别名。
              customName: category.customName,
            )
          : category;
    }
    for (final asset in assets) {
      byId.putIfAbsent(
        asset.categoryKey,
        () => AssetCategory(
          id: asset.categoryKey,
          calculationType: asset.type,
          labelKey: asset.type.name,
        ),
      );
    }
    return (assets, byId.values.toList());
  }

  static Future<void> saveCategoryState(List<AssetCategory> categories) async {
    await IcloudStorage.saveAssetCategoryChanges(() async {
      await SettingsService.setAssetCategories(
        categories.map((category) => category.toJson()).toList(),
      );
    });
    await IcloudStorage.saveSettings();
  }
}
