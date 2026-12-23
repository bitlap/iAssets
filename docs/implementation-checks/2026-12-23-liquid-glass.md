# Flutter 玻璃 UI 与三端检查

最终交付基于 2026-12-23 拉取的 master：`3c5f56c15e8b55939f46f28567b2edab423e480d`，工作分支 `codex/liquid-glass-ui`。验收初始版本为 `3.3.0+105`，本次内测使用 `3.3.0+106`。旧 TestFlight 工作树及既有 Android 工作树均保留；没有将旧分支缺少 `android/` 误记为最新代码不支持 Android。发布结果见[构建 106 检查记录](../release-checks/3.3.0-106-testflight.md)；本记录只说明 UI 验收范围。

## 界面与修正

Flutter 公共材质 `AppGlass` 覆盖底部导航与添加按钮、顶部币种与菜单、筛选控件、表单及确认浮层。列表、金额、图表与输入框继续使用实色内容底板。保留最新 master 的概览、图表、Android 平台实现与原有正文留白规则，不增加第三方依赖。

检查中修正：

- Android 底栏完整避开系统手势／三键导航区，iOS 沿用 Home 指示条间距。
- 矮窗口、大字与键盘组合下，标题可以滚动，关闭按钮保持完整点击范围；正文与必要时的操作区分别滚动，避免溢出或把保存入口挤到键盘后面。
- 主操作标签用 IndexedStack 显示当前状态，保留加载时占位，避免主题切换后文字偶发未绘出。
- 自绘首页与 AppBar 的系统栏图标跟随应用主题，覆盖手动主题与反向系统主题；旧 Android 导航栏底色由系统保留。
- 高对比度、辅助导航及反色模式回退实色。减少动态效果关闭相关动效。Flutter 当前没有独立的系统「减少透明度」字段，未声称已跟随该独立开关；这也不是苹果原生 Liquid Glass 的完整折射与融合效果。

## 自动化范围

- 56 组平台／窗口／主题／语言组合：Android 手机三键、手势及横屏，Android 平板横竖窗口，iPhone 小屏、Home 键、刘海与横屏，iPad mini、13 英寸、横屏、600 点半屏、320 点窄窗口。覆盖中文正常字号、阿拉伯语 RTL 两倍字号、高对比度、减少动态效果、键盘高度变化、菜单定位／返回、导航和实际保存。
- 系统栏补充验证手动与跟随系统主题来回切换。
- 完整 Flutter 回归及分析结果见下方最终记录。认证失败测试明确模拟失败返回，继续验证锁定和重试，没有改动生产认证判定。

## 原生运行与证据

只使用命名的专用模拟器和虚构演示组合。每个设备检查四个主页面、币种菜单、表单、保存、确认弹窗及主题切换；原生截图与 Flutter 图层分别保存。版本 106 的短窗口修正复查保存到 `android-phone-106-compact/` 和 `iphone-106-final/`。旋转请求与实际窗口方向分别记录，键盘以实际窗口 inset 和原生截图核对，不把请求本身当作通过。

| 设备 | 原生系统与实际范围 | 结果 |
| --- | --- | --- |
| Android 手机 `emulator-5580` | API 36；实际横竖屏；真实软件键盘及保存避让；状态栏、导航栏 | 已通过 |
| Android 平板 `emulator-5582` | API 36；实际横屏；真实软件键盘；双栏与系统栏。竖屏请求未改变实际窗口，竖屏只计布局测试 | 已通过上述范围 |
| iPhone `6C244847-40ED-4C49-9C19-FDC4CB879C8D` | iOS 27.3；实际横竖屏、软件键盘 inset 906／513 px、Flutter 保存与菜单测试 | 已通过上述范围；冷启动后原生截图复查通过 |
| iPad `CBC2372D-E110-4333-A268-C78C9AA9311A` | iPadOS 27.3；实际竖屏、双栏、浮动数字键盘与保存入口；横屏请求未改变窗口，横屏只计布局测试 | 已通过上述范围 |

早期构建 105 的 Android `internalDebug` 生产入口 `lib/main.dart` APK 已独立构建：包名 `org.bitlap.assets.internal`，版本 `3.3.0-internal`，实际构建号 `105`。它与集成测试宿主 APK 区分保存，详见 `output/liquid-glass-platform-review/android-apk.json`；不属于正式签名或已分发版本。

设备复查入口为 `scripts/review_glass_device.py`，只接受命名的专用模拟器，不操作真机。Android 通过每条命令的 `ANDROID_HOME`、`JAVA_HOME` 使用既有专用 SDK/JDK，没有改全局 Flutter 配置。示例：

```bash
python3 scripts/review_glass_device.py --platform android --device emulator-5580 --output output/liquid-glass-platform-review/android-phone-final
python3 scripts/review_glass_device.py --platform ios --cold-boot --device 6C244847-40ED-4C49-9C19-FDC4CB879C8D --output output/liquid-glass-platform-review/iphone-final
```

输出目录需为空。原生运行结果、实际尺寸、键盘 inset、原生截图、Flutter 图层与预览清单保存在本地忽略目录 `output/liquid-glass-platform-review/`。截图仅供 UI 核对，不是真实持仓或公告。

## 最终记录

- 基于最新 master 的版本 106 全量测试：1,341 项通过；短窗口真实数字输入及相关布局 73 项通过，iOS 原生 XCTest 20 项通过。
- 静态分析无问题；487 个 Dart 文件格式检查无变化；`git diff HEAD --check` 与 Python 语法检查通过。
- `lib/main.dart` 生产入口 iOS simulator debug 构建成功，实际构建号 106、最低 iOS 16.0；Android 生产入口 internal debug 构建成功。iOS 构建仍有既有 workmanager_apple 尚不支持 Swift Package Manager 的提示。
- 每设备保存 32 张 Flutter 图层与 8 张原生截图，汇总及哈希见 `output/liquid-glass-platform-review/platform-summary-106.json`。iPhone 早期两轮截图被原生测试残留的通知授权弹窗遮挡；`iphone-coldboot/` 冷启动专用模拟器后 32 项图层／8 张原生截图完成，目视复核深浅色、横竖屏及键盘，未改生产提醒逻辑。复查工具提供 `--cold-boot`，原生测试后可清理残留弹窗再采集。iPad 原生截图显示浮动数字键盘，虽 inset 为 0，也确有键盘显示，保存入口可见。
- iOS 最低支持版本仍为 16，Android 最低 API 仍为 24；本机原生运行环境为 iOS／iPadOS 27.3 和 Android API 36，未将最低支持版本或各厂商真机列为实测通过。Android 手机横屏键盘下发现输入行裁切，已在短窗口使用完整可用高度并收紧正文和操作区留白；新增回归检查金额输入行可完整滚动显示，保存按钮完整可见。
- 真机帧率、能耗、系统读屏操作，以及系统多任务分屏交互未进行完整人工验收；窗口尺寸、RTL、大字体、隐私语义和回退由自动化覆盖。
