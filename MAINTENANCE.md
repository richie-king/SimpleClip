# ClipTiny 维护手册

## 1. 产品边界

ClipTiny 是一个管理文本、图片与文件的原生 macOS 菜单栏应用：

- 后台轮询系统剪贴板（具备休眠暂停与根据操作空闲度自适应退避节能），文本、图片和文件合计保留条目数可配置为 50、100、200 或 500。
- `⌘⇧V` 是窗口开关：隐藏时打开，显示时关闭。
- `⌘F` 聚焦搜索框，支持多词 AND 匹配与中文拼音首字母/全拼搜索。
- `↑ / ↓` 选择记录，`PageUp / PageDown` 快速翻页；右侧预览区同步显示完整文本、图片、色卡或文件卡片。
- `Tab` 在搜索框与历史列表之间循环切换。
- `Enter` 将记录写回剪贴板、关闭窗口，并在有文本光标时粘贴到之前的应用。
- `⌥Enter` 纯文本格式清理粘贴（去除多余首尾空白与连续空行）。
- `⌘P` 切换记录置顶状态（置顶项常驻最前，不被容量限制裁剪）。
- `⌘⌫`：搜索框含有文字时快速清空搜索词；搜索框为空或列表聚焦时单条记录物理删除，并弹出悬浮撤销提示条（`⌘Z` 可恢复文本或图片）。
- `⌘S` 图片记录另存为本地 PNG 文件。
- `⌘R` 在访达中定位高亮文件记录。
- `⌘C` 将当前选中记录写回剪贴板并关闭窗口，不触发自动粘贴。
- `⌘1 / ⌘2 / ⌘3 / ⌘4` 快速切换“全部”、“文本”、“图片”、“文件”分类。
- `⌘O` 遇到链接记录时在默认浏览器中打开。
- `Esc` 关闭窗口；若搜索框中含有已输入内容，则按一次优先清空搜索词，再次按键关闭窗口。
- `⌘W` 隐藏窗口。
- 窗口支持调整大小与三种唤起位置偏好（居中/记忆位置、跟随鼠标指针、跟随输入光标）。
- 常见敏感凭证（GitHub Token, OpenAI Key, AWS Key, 私钥等）智能脱敏展示，并提供明文切换查看。
- 原生支持应用黑名单过滤与开机自启动配置（`SMAppService`）。
- 无网络请求、无第三方依赖、无 Dock 图标。

当前最低系统版本为 macOS 26，支持 Apple 芯片和 Intel Mac。

## 2. 交互状态与流程

### 全局快捷键

`GlobalHotKey` 使用 Carbon 的 `RegisterEventHotKey` 注册 `⌘⇧V`，因此“打开历史”
本身不需要辅助功能权限。

快捷键回调调用 `HistoryWindowController.toggle()`：

1. `window.isVisible == false`：调用 `show()`。
2. `window.isVisible == true`：调用 `hide()`。

不要把快捷键回调直接改回 `show()`，否则会破坏再次按键关闭的行为。

### 打开窗口

`show()` 会：

1. 记录当前最前方应用，供稍后恢复和粘贴。
2. 刷新列表与搜索结果。
3. 激活 ClipTiny 并显示浮动窗口。
4. 有记录时选中第一条，焦点始终放在搜索框，打开后可直接输入。

窗口采用紧凑的 Spotlight 布局：顶部搜索，左侧历史列表，右侧预览卡片，
底部快捷键提示和粘贴按钮。整体使用系统液态玻璃（`NSGlassEffectView`，带底层完全透明优化），标题栏按钮收起，右上角提供物理键帽质感的 `esc` 关闭按钮。

窗口位置只在控制器初始化时恢复，后续打开不会重新居中。恢复时会把宽高抬到
`HistoryWindowController.minimumSize`，避免预览区被挤没。

### 关闭窗口

`hide()` 会：

1. 保存当前窗口位置和大小。
2. 隐藏窗口。
3. 清空本次搜索词并恢复完整列表。
4. 重新激活打开 ClipTiny 前使用的应用。

右上角 `esc` 按钮调用 `hide()`。`Esc` 由搜索框命令代理或
`ShortcutPanel.cancelOperation` 转发：搜索框有文字时优先清空搜索词，再次按键调用 `hide()`；`⌘W` 由
`ShortcutPanel.performKeyEquivalent` 捕获后调用同一个 `hide()`。

### 搜索

`ShortcutPanel.performKeyEquivalent` 捕获 `⌘F`，并让搜索框成为第一响应者。
搜索使用 `localizedCaseInsensitiveContains`，不区分大小写。优先保留仍匹配的选中项，
否则选择第一项。在搜索框中按上下键切换记录、`PageUp/Down` 翻页、回车粘贴；按 `⌘⌫` 快速清空搜索框内容（若搜索框为空则删除选中记录）；输入法组词期间由系统处理按键。
图片记录用一句描述（例如 `图片 2560 × 1440`）参与搜索。
搜索无匹配时，空状态图标自动切换为放大镜提示。

`refresh()` 会记住选中记录的 `id` 并在 `reloadData()` 之后按 `id` 恢复选择，
这样窗口开着时复制了新内容，用户正在看的那条不会被顶掉。

### 预览

窗口右侧是常驻预览卡片，顶部水平基线与左侧分类栏完全平齐，跟随列表选中项刷新：

- 文本记录：只读 `NSTextView`，常规文本使用系统排版，代码/JSON/Shell 自动使用等宽字体与语义语法高亮（JSON 支持一键切换缩进格式化预览）；搜索时自动高亮匹配词并滚动定位到首处命中位置。
- 颜色记录：识别 `#RRGGBB`、`#RGB` 等十六进制颜色，展示支持透明棋盘格的大色块色板、HEX/RGB 色值及一键复制按钮。
- 链接记录：识别 HTTP(S) URL，展示外链标识并提供“打开链接 (⌘O)”快捷操作。
- 图片记录：解密原图后按比例缩小显示，预览图自身绘制圆角微边框与透明底纹，不放大小图，支持 `⌘S` 另存为 PNG。
- 图片文件缺失时显示“图片文件已丢失，无法预览”，不影响其他记录。
- 预览顶栏常驻“置顶 / 已置顶 (⌘P)”快捷切换胶囊按钮；列表行支持悬停快捷置顶/删除、原生右键菜单以及拖拽输出到其他应用或访达。

列表行高为 56pt，鼠标滑过悬停与选中样式与键盘上下选中保持一致（采用系统强调色微浅背景与左侧高亮圆角胶囊条，并随鼠标滑过平滑切换选中与预览更新）：
- 图片项使用 32x32 铺满缩略图并带 0.5pt 描边；
- 颜色项在图标框直接呈现对应色彩色块；
- 链接、代码与纯文本各自呈现专属语义符号与微背景色。
主行显示正文第一行（清理前置空格缩进），副行显示下一行摘要或类型与大小，完整内容保留在预览中。

### 时间戳

列表右侧在一分钟内显示“刚刚”，当天记录显示 `HH:mm`，更早的记录显示 `MM/dd`。
预览顶部显示相对时间与大小，底部显示 `yyyy-MM-dd HH:mm:ss` 完整时间；
列表悬停提示也包含完整时间。固定时间格式使用 `en_US_POSIX` 区域。

### 选择与粘贴

列表双击或按 `Enter` 后：

1. 用所选记录替换系统剪贴板：文本写 `.string`；图片写 `.png`，并附带 `.tiff`
   以兼容只认 TIFF 的旧应用。
2. 通过 `onPasteboardWrite` 把新的 `changeCount` 交给 `ClipboardMonitor`，
   这次写入不会被再记一遍，历史顺序保持不变。
3. 调用 `hide()`：保存窗口位置、关闭窗口、清空搜索并激活之前的应用。
4. 检查辅助功能权限；已授权时直接使用，未授权且尚未提示过时只请求一次。
5. 有权限时，检查系统级焦点元素是否能接受文本输入（`AXValue` 可写、
   有 `AXSelectedTextRange`，或角色是 `AXTextField` / `AXTextArea` /
   `AXComboBox`）。目标应用刚被激活时焦点可能还没就绪，所以最多重试 10 次，
   间隔 0.12 秒。
6. 明确是非文本控件时不粘贴；部分应用不暴露完整 AX 信息时，目标应用回到前台后
   最后兜底发送一次 `⌘V`。
7. 无辅助功能权限时只完成复制；首次自动粘贴会请求一次授权，拒绝后不重复弹窗，
   用户可在“系统设置 → 隐私与安全性 → 辅助功能”中手动授权。

读取剪贴板、搜索、预览以及全局快捷键都不依赖辅助功能权限。

## 3. 数据、隐私与持久化

### 历史记录

数据文件：

```text
~/Library/Application Support/ClipTiny/history.enc
~/Library/Application Support/ClipTiny/images/<记录 id>.img
~/Library/Application Support/ClipTiny/images/<记录 id>.thumb
```

规则：

- 启动时从 macOS 钥匙串读取 256 位随机密钥。
- 历史先编码为 JSON，再使用 CryptoKit AES-GCM 加密；磁盘上没有明文历史。
- 图片不进 JSON。原图和缩略图各自单独用同一把密钥加密成 `.img` 和 `.thumb`，
  JSON 里只留尺寸、字节数和 SHA-256 摘要。
- 密钥保存在当前用户的 macOS 登录钥匙串，不写入项目目录或历史文件。
- 首次创建和同一构建的日常访问通常无提示。由于当前使用 ad-hoc 签名，应用升级
  后代码身份会变化，macOS 可能要求确认钥匙串访问；选择“始终允许”即可。
- 数据目录和 `images/` 权限固定为 `700`，加密文件权限固定为 `600`。
- 钥匙串不可用时采用失败关闭策略：文本仍可在本次运行中使用但不写盘；图片直接
  不保存，绝不会留下明文图片文件。
- 重复文本会删除旧项并移动到列表顶部；重复图片按 PNG 的 SHA-256 摘要判断，
  只把已有记录移到顶部，不再复制一份文件。
- 空字符串不保存，但不会擅自裁剪空格和换行。
- 写入后只保留配置数量内的最新记录，被挤掉的图片记录会同时删除对应文件。
- 保留条目数通过菜单栏的“保留条目数”配置，可选 50、100、200 或 500，默认 100；
  配置保存在 UserDefaults 的 `MaximumHistoryItemCount`。调小上限会立即裁剪历史。
- “清空历史”会删除全部图片文件；启动加载成功后还会清理没有对应记录的孤儿文件。
- 加密后原子写入，应用退出后记录仍存在。
- 解码历史时缺少 `kind` 字段的记录按文本处理，图片相关字段允许缺省。

### 图片规则

- 识别的剪贴板类型：`public.png`、`public.tiff`、`public.jpeg`、
  `com.compuserve.gif`。
- 一律转成 PNG 保存，因此 GIF 只保留第一帧，动图会失去动画。
- 缩略图最长边 128 像素，列表用 `NSCache` 缓存最近 60 张，避免滚动时反复解密。
- 单张图片上限：源数据 64 MB、转换后的 PNG 20 MB，超过就跳过不记录。
- 剪贴板同时有图片和文字时的取舍在 `ClipboardImage.prefersImage(in:)`：
  没有文字，或文字只是图片地址（`http://`、`https://`、`file://`、`data:image/`）
  或图片文件名（`.png`、`.jpg` 等后缀）时按图片处理；其余按文字处理，避免带图
  富文本被记成一张图。判断不能用“有没有空格”，中文正文本来就没有空格。

### 忽略的内容

剪贴板包含以下类型时会被忽略：

```text
org.nspasteboard.TransientType
org.nspasteboard.ConcealedType
org.nspasteboard.AutoGeneratedType
```

这能避开部分密码管理器和应用明确标记的敏感或临时内容，但无法保证识别所有
第三方应用的敏感数据格式。

### 窗口位置

窗口位置存入 `UserDefaults`，键名为：

```text
HistoryWindowFrame
```

恢复时会检查保存的矩形是否与任一屏幕的 `visibleFrame` 相交，避免窗口落在
已断开的外接显示器上。

### Bundle Identifier

当前标识：

```text
com.local.ClipTiny
```

修改此标识会改变 UserDefaults、辅助功能授权和系统识别的应用身份。正式发布前
应换成稳定且属于开发者的反向域名标识，之后不要随意更改。

## 4. 源码结构

```text
ClipTiny/
├── Package.swift
├── Resources/
│   ├── AppIcon.icns
│   └── Info.plist
├── Sources/ClipTiny/
│   ├── main.swift
│   ├── AppDelegate.swift
│   ├── ClipboardMonitor.swift
│   ├── ClipboardImage.swift
│   ├── GlobalHotKey.swift
│   ├── KeychainKeyStore.swift
│   ├── HistoryStore.swift
│   ├── ImageVault.swift
│   ├── HistoryWindowController.swift
│   ├── HistoryRowView.swift
│   ├── HistoryPreviewView.swift
│   ├── PasteService.swift
│   ├── PinyinHelper.swift
│   └── SensitiveMasker.swift
├── scripts/
│   ├── build-app.sh
│   ├── make-icon.sh
│   └── MakeIcon.swift
├── README.md
└── MAINTENANCE.md
```

职责：

- `main.swift`：创建并运行 `NSApplication`。
- `AppDelegate.swift`：组装组件、菜单栏图标、菜单命令、开机自启、排除应用及偏好配置。
- `ClipboardMonitor.swift`：后台轮询系统剪贴板，支持休眠暂停、自适应退避节能、后台异步图片转码、文件捕获与应用黑名单。
- `ClipboardImage.swift`：判断图片与文本优先级，提供快速数据读取与后台 PNG 缩略图转码。
- `GlobalHotKey.swift`：注册和释放全局 `⌘⇧V`。
- `KeychainKeyStore.swift`：创建或读取仅限本机的历史加密密钥。
- `HistoryStore.swift`：数据模型（文本/图片/文件/置顶）、去重、置顶优先裁剪、AES-GCM 加密、防抖异步写盘与优雅退出同步 flush。
- `ImageVault.swift`：图片文件的加密读写、缩略图缓存、删除与孤儿清理。
- `HistoryWindowController.swift`：Spotlight 浮动窗口生命周期、快捷键派发、列表数据源与多种弹出定位策略。
- `HistoryRowView.swift`：单元格行视图，支持置顶图标、文件图标与敏感信息脱敏摘要。
- `HistoryPreviewView.swift`：解耦的右侧预览卡片视图，展示文本、代码、色板、大图及文件元数据，并提供敏感内容明文切换开关。
- `PasteService.swift`：辅助功能焦点与光标可用性检测、自动化 `⌘V` 注入与纯文本格式清理。
- `PinyinHelper.swift`：系统原生 `CFStringTransform` 中文拼音首字母与全拼提取及多词 AND 搜索匹配器。
- `SensitiveMasker.swift`：常见 API Token、OpenAI Key、AWS 密钥及私钥的正则识别与脱敏遮蔽。
- `Info.plist`：应用标识、版本、最低系统版本、`CFBundleIconFile` 以及 `LSUIElement`。
- `MakeIcon.swift` / `make-icon.sh`：生成 `Resources/AppIcon.icns`。

### 应用图标

图标是代码画出来的，仓库里不存 PNG 素材：

- `MakeIcon.swift` 在 1024×1024 的坐标系里描述图形，十个尺寸各自按比例重新
  矢量绘制，比从大图缩小清楚。
- `make-icon.sh` 编译它、输出 `.iconset`，再用 `iconutil` 打成
  `Resources/AppIcon.icns`。
- 只有改了图形才需要重新生成，日常构建不跑：

```sh
chmod +x scripts/make-icon.sh
./scripts/make-icon.sh
```

- `build-app.sh` 把 `AppIcon.icns` 复制进 `Contents/Resources/`，并在签名后
  `touch` 一下 `.app`，否则 Finder 会继续显示缓存的旧图标。
- `Info.plist` 里的 `CFBundleIconFile` 写的是不带后缀的 `AppIcon`。
- 菜单栏图标是另一回事，用的是 SF Symbol `clipboard`（见 `AppDelegate`），
  菜单栏需要单色模板图，不要换成这个彩色图标。
- 因为 `LSUIElement` 为真，应用没有 Dock 图标，这个图标只在 Finder、
  登录项列表这类地方出现。

## 5. 本地开发与构建

### 环境

- macOS
- 带 macOS 26 或更新 SDK 的 Apple Command Line Tools 或完整 Xcode
- Swift 5.9 兼容工具链
- 不需要下载依赖

构建脚本使用 `xcrun --sdk macosx --show-sdk-path` 返回的当前 SDK。
最低运行版本为 macOS 26。窗口主体直接使用 `NSGlassEffectView` 原生液态玻璃，
外观由系统管理，包括浅色、深色以及辅助功能设置。

### 构建通用应用

在项目根目录运行：

```sh
chmod +x scripts/build-app.sh
./scripts/build-app.sh
```

脚本分别编译 `x86_64` 和 `arm64`，再通过 `lipo` 合并为通用二进制，并进行
ad-hoc 本地签名。输出位置：

```text
outputs/ClipTiny.app
```

编译缓存和中间二进制位于 `work/`，可安全删除并重新生成。

### 验证

每次发布至少运行：

```sh
codesign --verify --deep --strict --verbose=2 outputs/ClipTiny.app
lipo -archs outputs/ClipTiny.app/Contents/MacOS/ClipTiny
plutil -lint outputs/ClipTiny.app/Contents/Info.plist
outputs/ClipTiny.app/Contents/MacOS/ClipTiny --verify-keychain
```

第二条命令应输出：

```text
x86_64 arm64
```

### 压缩发布包

不要用普通文件复制破坏 `.app` 结构。使用：

```sh
ditto -c -k --keepParent \
  outputs/ClipTiny.app \
  outputs/ClipTiny-universal.zip

unzip -tq outputs/ClipTiny-universal.zip
shasum -a 256 outputs/ClipTiny-universal.zip
```

打包前同步更新 `Resources/Info.plist` 中：

- `CFBundleShortVersionString`
- `CFBundleVersion`

当前构建是 ad-hoc 签名，适合本机使用和内部测试。对外分发时应使用 Apple
Developer ID 签名并完成 notarization，否则 Gatekeeper 可能警告或阻止打开。

## 6. 回归测试清单

### 自动化测试

运行 `./scripts/test.sh`（macOS 26+，macOS 26 或更新 SDK）。脚本将构建和模块缓存
放在已忽略的 `work/` 下，并补齐 Command Line Tools 的测试框架搜索路径。
GitHub Actions 配置位于 `.github/workflows/tests.yml`，使用 `macos-26` 运行环境，
在推送、拉取请求和手动触发时执行同一脚本。
测试代码位于 `Tests/ClipTinyTests/HistoryTests.swift`，通过 `@testable import ClipTiny`
测试应用模块，不启动菜单栏应用。

- 文本去重、空内容忽略、容量上限及设置恢复。
- AES-GCM 历史读写、文件权限、错误密钥和损坏文件处理。
- 图片去重、缩略图尺寸、无效图片拒绝、加密存储及裁剪/清空/孤儿清理。
- 启动前剪贴板内容忽略、自身写回忽略、敏感类型忽略、文本与图片优先级。
- 旧版文本记录解码。
- 单条记录删除与关联图片资源级联清理。
- 记录置顶与容量缩容时的置顶项绝对保留。
- Finder 本地文件与文件夹历史捕获与读写恢复。
- 中文拼音首字母匹配、全拼检索与多词空格 AND 搜索。
- 敏感 API Token、Key 及私钥智能识别脱敏。
- 应用黑名单过滤。
- 存储防抖异步写入与同步 flush。
- 纯文本清理与空白规范化。

`HistoryStore` 的测试构造器注入临时目录、随机密钥和独立 `UserDefaults`；
`ClipboardMonitor` 注入专用 `NSPasteboard` 并直接执行一次采集，无需等待定时器。
默认构造方式仍使用应用存储目录、钥匙串和系统剪贴板。
新增用例必须延续隔离方式，不能访问用户真实剪贴板历史或更改标准偏好设置。

### AppKit UI 集成测试

在图形登录会话中运行 `CLIPTINY_UI_TESTS=1 ./scripts/test.sh --filter UITests`。
`Tests/ClipTinyTests/UITests.swift` 包含 6 项测试，默认关闭，显式开启后会短暂显示
真实窗口。每项通过 `MainActor.run` 完成初始化、交互和清理，避免测试宿主将
同步初始化调度到后台线程。历史和窗口设置均使用独立临时存储。

覆盖搜索文本输入、分类控件 action、窗口快捷键响应链、字段编辑器导航、
刷新后的选中项保留、Esc 清空/关闭、关闭按钮、窗口重新打开与尺寸恢复，
以及浅深色下最小尺寸的基础布局断言。

这些检查不发送系统级鼠标键盘事件，也不评估截图视觉质量；不覆盖真实全局
快捷键注册、跨应用焦点恢复或粘贴。布局检查只验证可见尺寸、约束歧义和
粘贴按钮边界，仍需按下方清单进行完整视觉检查。

### 桌面端到端与打包验证

`./scripts/test-desktop.sh` 编译两个测试应用：使用生产 `AppDelegate`、窗口、监控器和
全局快捷键代码的隔离历史应用，以及支持图片附件的原生富文本接收器。
桌面驱动通过 CGEvent 发送真实按键；测试状态文件仅用于观察结果，不直接调用
被测窗口的操作方法。运行期间会短暂退出原 ClipTiny 并接管焦点，请勿同时操作。
正常结束或捕获测试失败后，脚本恢复原应用与内存中保存的剪贴板内容。
强制杀死驱动或系统崩溃无法保证恢复；若发生，请重新打开原应用。

报告在 `work/desktop-tests/run.*/results.json` 中分别列出通过、跳过与失败项目。
新编译的测试应用可能没有辅助功能权限：驱动会验证无授权降级路径，并明确跳过
自动文本/图片粘贴和授权后的非文本目标保护。若要测试完整路径，需要用户为
`work/desktop-tests/ClipTinyFixture.app` 授予权限后重跑；脚本不自动修改系统授权。
接收器是专用原生 AppKit 应用，测试结果不代表所有第三方应用兼容性。

`./scripts/verify-app.sh` 在构建后验证应用结构、双架构、最低系统版本、LSUIElement、
资源一致性、签名，以及压缩后再解压的签名/执行权限/二进制完整性。
只验证本地 ad-hoc 签名，不代表已完成 Developer ID 签名或公证。

### 手动回归

仍需人工验收真实钥匙串授权、不同第三方应用、Spaces、多显示器恢复与视觉效果。
辅助功能授权后的自动粘贴是否已覆盖，以当次桌面测试报告为准。
每次改动交互或打包后手动验证：

1. 启动后只出现菜单栏图标，没有 Dock 图标。
2. 复制新文本后，`⌘⇧V` 能看到记录。
3. 连续复制相同文本时只保留一条，并移动到顶部。
4. 截图或复制图片后出现图片记录，列表有缩略图，右侧能看到整张图。
5. 重复复制同一张图只保留一条，`images/` 里不会多出文件。
6. 选中图片按 `Enter`，能粘贴进支持图片的应用（备忘录、聊天窗口等）。
7. 菜单栏可切换保留 50、100、200 或 500 条；调小上限后多出的最旧记录及其
   图片文件立即被删除，重启后配置仍然生效。
8. `⌘⇧V` 第一次打开、第二次关闭、第三次仍能打开。
9. 移动或缩放窗口后用快捷键关闭，再打开时位置和大小保持不变。
10. `⌘F` 能从列表聚焦搜索框，中文和英文搜索均可用。
11. `↑ / ↓`、`Enter`、双击、`Esc` 和 `⌘W` 行为正确，预览随选中项变化。
12. 光标停在输入框时按 `Enter` 会自动粘贴，窗口同时关闭。
13. 光标不在输入框（例如停在 Finder）时按 `Enter` 不粘贴，之后手动 `⌘V`
    能拿到内容。
14. 粘贴之后历史顺序不变，不会多出一条重复记录。
15. 无辅助功能权限时仍会复制所选内容，不崩溃。
16. 退出并重启后历史和图片仍存在。
17. `history.enc` 中搜索不到任何已复制的明文，`images/` 下的文件不是可打开的
    图片，权限均为 `600`。
18. 钥匙串包含 ClipTiny 的密钥，正常启动和读取不会要求用户输入密码。
19. 外接显示器断开后，窗口不会恢复到不可见区域。
20. 菜单中的“清空历史”会同时清掉 `images/` 下的文件；“退出”可用。
21. Finder 里 `outputs/ClipTiny.app` 显示为“应用程序”并带自定义图标，
    `Contents/Resources/AppIcon.icns` 存在。
22. Apple 芯片和 Intel 架构均存在，签名与压缩包校验通过。
23. “全部 / 文本 / 图片 / 文件”筛选可与搜索组合使用；没有结果时显示空状态并禁用粘贴按钮。
24. 切换系统浅色、深色与辅助功能显示设置时，导航材质和正文颜色随系统变化。
    在最小窗口尺寸下检查列表、图片、长文本及空状态。

## 7. 常见修改注意点

- 调整历史上限：修改 `HistoryStore.maximumCount`，并同步更新界面文案和文档。
- 调整图片体积上限：`HistoryStore.maximumImageBytes` 和
  `ClipboardImage.maximumSourceBytes` 要一起看，前者是入库上限，后者是解码前
  的保护。
- 调整缩略图尺寸：修改 `ClipboardImage.thumbnailMaxSide`；已有记录的缩略图不会
  重新生成。
- 调整轮询性能：修改 `ClipboardMonitor.start()` 的时间间隔和 `tolerance`；过短会
  增加唤醒次数，过长会让记录出现延迟。
- 修改快捷键：同步修改 `GlobalHotKey`、菜单标题、README 和本手册。
- 增加文件或富文本支持：需要重做数据模型和隐私策略，走 `ImageVault` 那种
  “大对象单独加密存盘、JSON 只留元数据”的思路，不要把大对象塞进 JSON。
- 修改自动粘贴判定：`focusedElementAcceptsText()` 放宽会让 ClipTiny 在非输入区
  也发 `⌘V`（例如在 Finder 里触发意外操作），收紧则会在一些不暴露辅助功能信息
  的应用里失去自动粘贴，只能手动 `⌘V`。
- 修改窗口显示策略：必须回归测试快捷键开关、前台应用恢复和自动粘贴目标。
- 修改 Bundle Identifier 或签名身份后，辅助功能权限通常需要重新授权。
