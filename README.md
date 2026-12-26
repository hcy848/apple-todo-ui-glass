# 苹果todo

原生 SwiftUI 专注应用。一个通用 iOS/iPadOS target 和一个 WidgetKit 实时活动扩展，最低系统版本为 18.0。界面使用原创配色和布局。6.3 英寸 iPhone 使用底部导航，12.9 英寸 iPad 宽窗口使用侧栏和双栏专注面板，窄分屏自动收起。工程没有第三方包、内购、订阅或广告。GitHub 同步可按需启用。

## 工程内的功能

- 待办、清单、搜索、备注、每天重复、单次或每日通知，以及每项待办的每日专注目标。
- 正计时、倒计时和番茄循环，可暂停、继续、跳过休息和结束。下一阶段由用户启动，正计时的单次上限为 8 小时。
- 本机记录包含有效专注区间，排除暂停和休息。周、月、90 天统计按本地日历分桶，可导出全部 CSV。
- 灵动岛和锁屏实时活动使用系统计时文字显示当前阶段已用时。主界面倒计时另外显示剩余时间。切换到前台时会按真实截止时间结算，达到截止时间后实时活动停止增加，活动状态在应用恢复时更新。
- 本地雨声、导入本机背景音、主题、每日目标和离开应用时暂停。待办通知需要在设置里授权。计时、待办通知分别设置。
- Apple 健康正念训练写入为可选构建功能。导出只提交实际专注区间，重复导出使用同一同步标识。基础构建不调用 HealthKit。

多人自习室、排行榜、Apple Watch 版本、系统级应用屏蔽和持续强制提醒尚未实现。

## 在两台设备启用 GitHub 同步

1. 新建一个专用于同步的 GitHub 私有仓库，初始化 README，保留默认分支。建议把数据仓库和 Actions 源码仓库分开。
2. 在 [GitHub 细粒度访问令牌设置](https://github.com/settings/personal-access-tokens) 中选择这一个数据仓库，开启 **Contents → Read and write**，并设置过期时间。每台设备可以使用各自的令牌。将令牌直接输入 App，钥匙串仅在该设备保存。
3. iPhone 和 iPad 都进入 **设置 → GitHub 同步 → 连接私有仓库**，填写相同的 `所有者/仓库名`。可以点 **立即同步**。应用进入前台时、前台停留每 60 秒，以及本机数据变更后会尝试同步。
4. 在 iPhone 新建待办，从 iPad 拉取；再在 iPad 编辑并完成专注后从 iPhone 拉取。可用飞行模式分别创建两个不同的待办，再恢复网络，验证二者都被保留。

`apple-todo-sync.json` 包含待办、清单、每日完成标记、专注计划和已保存的专注记录。正在运行的计时、通知/主题设置、音频和凭据保留在发起设备。若两台设备同时修改同一条待办，使用全序写入版本选出一个版本；对不同待办的变更可以合并。删除标记会同步，防止未联网设备恢复已删除条目。仓库保留 Git 历史，已获仓库访问权限的成员仍可能看到旧版本。同步文件的编码数据上限为 950 KB，超过时本机数据仍保留。切换仓库会合并本机数据与新仓库，请先核对仓库名。

## 在 Xcode 中运行或导出 IPA

1. 在 Mac 上用 Xcode 27 打开 `AppleTodo.xcodeproj`，选择 `AppleTodo` scheme。
2. 在工程级 Build Settings 找到 `APPLETODO_BUNDLE_ID`，改为你开发团队可用的唯一值。扩展会自动使用其 `.live` 后缀。在两个 target 的 Signing & Capabilities 选择同一个 Team 和自动签名。
3. 选择已连接的 iPhone 或 iPad 并运行。签名和设备注册需按所用开发团队的权限完成。若需要可发送给已登记设备的 IPA，选择通用 iOS 设备，依次执行 **Product → Archive → Distribute App → Release Testing**。
4. 如需启用 Apple 健康，在支持 HealthKit 的开发团队中启用 App ID 的 HealthKit 能力，在 **AppleTodo** target 的 Build Settings 设置 `APPLETODO_FEATURES = APPLETODO_HEALTHKIT` 与 `APPLETODO_ENTITLEMENTS = App/Health.entitlements`，再刷新签名配置。只向用户请求正念训练写入权限。

## 用 GitHub Actions 构建和导出

将这个目录（包括隐藏目录 `.github`）作为一个源码仓库的根目录。`AppleTodo iOS and iPadOS` 工作流包含三个环境：

| 用途 | Runner | 工具链 |
| --- | --- | --- |
| 6.3 英寸 iPhone 16 Pro 模拟器和通用构建 | `xcode-27` | Xcode 27.0、iOS 27 SDK |
| 检查较旧的编译器兼容 | `macos-26` | Xcode 26 |
| 12.9 英寸第六代 iPad Pro 模拟器和通用构建 | `macos-15` | Xcode 16.4、iPadOS 18.5 SDK |

两项模拟器作业安装并启动应用，把屏幕截图放到 Actions artifacts。最低部署版本仍为 18.0。Xcode 26 的构建使用 iOS 26 SDK，iOS 27 SDK 和模拟器由 Xcode 27 作业覆盖。

签名导出需要 Apple Distribution 证书和两个 Ad Hoc provisioning profile，它们分别对应 App 与实时活动扩展。两台要安装的设备必须在相应 profile 的设备列表中。把值录入源码仓库的 **Settings → Secrets and variables → Actions**：

| 类型 | 名称 | 值 |
| --- | --- | --- |
| Variable | `APPLETODO_TEAM_ID` | Apple Developer Team ID |
| Variable | `APPLETODO_BUNDLE_ID` | 主 App Bundle ID，扩展使用 `.live` 后缀 |
| Secret | `APPLETODO_CERT_BASE64` | Base64 编码的 Apple Distribution `.p12` |
| Secret | `APPLETODO_CERT_PASSWORD` | `.p12` 密码 |
| Secret | `APPLETODO_APP_PROFILE_BASE64` | Base64 编码的 App Ad Hoc profile |
| Secret | `APPLETODO_LIVE_PROFILE_BASE64` | Base64 编码的扩展 Ad Hoc profile |

在 **Actions → AppleTodo iOS and iPadOS → Run workflow** 勾选 `signed_ipa`。成功后从 **AppleTodo-signed-IPA** artifact 取出 `.ipa`。同步令牌只用于设备上的同步功能，无需填写到 Actions。Actions 导出使用基础构建；若要加 Apple 健康，另用启用该能力的签名配置构建。

## 验证

Foundation 层可独立验证。运行以下命令会编译并执行快测：

```sh
swiftc App/FocusModel.swift App/SyncReplica.swift Tests/FocusModelChecks.swift -o /tmp/apple-todo-focus-checks
/tmp/apple-todo-focus-checks
swiftc App/FocusModel.swift App/SyncReplica.swift App/GitHubContents.swift Tests/SyncChecks.swift -o /tmp/apple-todo-sync-checks
/tmp/apple-todo-sync-checks
```

在 iPhone 6.3 英寸和 12.9 英寸 iPad Pro 上还需检查：

- iPhone iOS 27 竖屏、横屏和动态字体；iPadOS 18 全屏和分屏。
- 启动 1 分钟倒计时，切到锁屏，确认已用时继续增长；iPhone 的灵动岛检查紧凑和展开显示。
- 暂停时已用时保持固定，继续后衔接。到时收到通知，重新打开应用后记录只保存一次；番茄循环下一阶段可以启动。
- 在系统设置关闭实时活动后仍能正常使用专注。锁屏活动何时显示由系统和设备状态决定。
- 启用可选 Apple 健康构建时，验证授权、拒绝授权、重复导出和健康数据的时间范围。

在本次 Linux 环境运行了计时和模拟 GitHub Contents API 的同步快测，以及 Swift 语法、工程和工作流检查。真实 GitHub 双机联网、Actions macOS 编译、模拟器和签名导出仍需在配置后的仓库执行。此交付是 Xcode 源码压缩包。

## 本轮界面与实时活动更新

- 首页调整为“待办”主屏：顶部日期与同步状态、专注入口、新建待办与快捷菜单；待办以半透明玻璃卡片呈现，可完成、开始计时、编辑和删除。
- 底部四个主要入口调整为“待办 / 待办集 / 数据统计 / 我的”。iPad 继续使用侧边栏与宽屏内容区。
- iOS 26 及更新版本在 Swift 6.2+ 编译时使用 SwiftUI `glassEffect`；iOS 18 运行时回退到系统 `ultraThinMaterial`，避免旧系统失去可读性。系统 Tab Bar 和 Dynamic Island 保留原生系统材质。
- 个人中心整理为云同步、历史时间轴、外观、专注计划和背景音分组。
- 统计新增 24 小时专注时段分布和近 12 个月趋势图。
- 锁屏实时活动将大号已专注时长放在首位，下面显示任务名称和“专注中 / 休息中 / 已暂停”；灵动岛紧凑态显示图标与计时，展开态显示任务、状态和进度。

兼容策略：项目最低部署版本仍为 iOS/iPadOS 18.0。Xcode 26/27 使用 Swift 6.2+ 编译时可启用 iOS 26+ 的原生玻璃效果；旧编译器构建不会引用新 SDK API，旧系统使用 Material 回退。需要在对应真实设备上确认最终视觉效果和灵动岛状态。
