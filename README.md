# Trace · 待办 / 周报 / 月报 Mac 应用

**[下载最新安装包](https://github.com/ChanClay/trace/releases/latest)** · macOS 15+ · universal（Apple Silicon / Intel）

原生 SwiftUI 应用（无需 Xcode 即可编译），图标见 `Resources/Trace.icns`，用于管理待办，并一键生成 **周报**（markdown 列表）与 **月报**（整段总结）。

## 功能

- **看板三行**：待办 / 进行中 / 已完成 三个 row，每条待办是一张卡片；**拖拽卡片即可换状态**，右键可改状态、移动项目线、归档或删除。三个分组的标题可**点击折叠 / 展开**（手风琴），卡片自动换行铺满窗口宽度，长标题完整换行显示。
- **详情弹窗**：点击卡片打开详情（右上角 ✕、Esc 或「取消」均可关闭），可改标题、项目线、日期、状态，并可写备注；状态为「已完成」时出现**完成时间**可改，默认为改状态的那一刻；可勾选**持续事项**。
- **拖拽删除托盘**：内容区底部居中有一个回收站托盘（默认只有一个小 🗑 图标，鼠标移上去才展开），把卡片拖进去松手即删除；删除后底部 toast 里带「撤销」，6 秒内可恢复。
- **两级筛选**：侧栏按项目线筛选（全部待办 / 项目线 / 未分类 / 归档），顶部搜索框旁的**筛选按钮**按时间筛选（全部 / 今天 / 本周 / 本月，选本周本月时可翻周期）；搜索同时匹配标题与备注。**归档视图**下时间筛选左侧还有一个**项目线筛选**按钮（全部项目线 / 未分类 / 各项目线），放在顶栏而非侧栏，切换视图时侧栏结构与布局保持不变。
- **三态配色**：待开始=黄、进行中=绿、已完成=紫；看板行头、卡片左侧色条、卡片状态点、详情里的状态选择器统一用色。
- **周报**：输出 Markdown 源码（格式见下方示例），支持「按周」（工作周 = **周一 ~ 周五**，周六周日的待办归入同一周，不会遗漏）与「自定义区间」（任选起止日期，含快捷区间：最近 7 天 / 最近 30 天 / 本月 / 上周）两种模式，输出 markdown 与 `week.md` 一致，多周之间以 `---` 分隔；

```markdown
## 10.8-10.10

### 原ai建站系统
- 完成 10 个客户站的 Pagespeed 优化处理。

### 新ai建站系统
- 调整项目创建存储逻辑。
- 同步更新相关页面。
```

  支持「复制」「另存为…」（另存为由你自己选择路径）。
- **月报**：默认按本地模板生成一段总结；开启 AI 后调用 OpenAI 兼容接口（DeepSeek / Kimi / 通义等）依据本月记录撰写单段式总结。支持「复制月报」「另存为…」。
- **Markdown 记事本**：侧栏「工具 → Markdown 记事本」（或工具栏「记事本」按钮）进入；左侧是笔记列表（可搜索、新建、右键删除并支持撤销），右侧可在「编辑 / 分栏 / 预览」间切换（**打开、切换笔记默认预览模式，只有新建笔记时分栏**），输入时实时预览。预览支持标题、列表、任务列表、引用、表格与分隔线，**目录链接 `[目录](#某标题)` 点击即可在预览内滚动跳转**（支持中文标题、`#1-前言` 这类 GitHub slug、同名标题 `-1`）；**代码块右上角常驻「复制」按钮**，点一下即可复制该段代码，顶部「复制全文」可一次复制整篇 Markdown 源码；还支持「打开」磁盘上的 .md 文件导入、「另存为 .md」导出。
- **记事本图片**：预览直接渲染 `![说明](地址)` 图片，支持网络地址（http/https）与本地文件（相对路径、绝对路径、`~`、`file://`）。顶部「插入图片」会把选中的图片复制到数据目录并自动插入引用；**复制图片 / 截图后直接 Cmd+V 粘贴**，或把图片文件拖进编辑器，也会自动存图并插入引用（剪贴板里本来就有文字时仍按普通文本粘贴）。图片右上角可**一键复制图片**到剪贴板，点击图片可放大查看，右键还能在 Finder 中显示。
- **AI 配置**：设置 → 月报 AI 中填写接口地址、模型名称、API 密钥（存系统钥匙串），可点「测试连接」验证；月报弹窗里若未配置会直接提示并可一键跳转设置。
- **窗口记忆**：主窗口的宽、高与位置会被记录下来（设置 → 窗口 可查看当前值），**每次打开 Trace 都沿用同一份窗口数据**；宽高沿用上次记录，左右始终在所属屏幕上居中，顶部距离保持不变；拖动或缩放窗口后自动更新，下次打开即以此为准；「恢复默认窗口大小与位置」可回到默认的 920 × 680。

- **自动检查更新**：启动时、切回前台时以及运行期间每半小时（均受「1 小时内最多一次」约束）静默请求 GitHub Releases 的最新版本，比当前版本新时主窗口顶部出现提示条，可直接「下载」dmg 或看「更新说明」，点「×」表示这一版以后再说；设置 →「关于」也可手动检查、查看更新说明、忽略该版本；菜单栏「检查更新…」同样可用。检查只请求 `api.github.com` 的版本号，不上传任何本地数据。
- **持续事项**：详情页可把任意待办标记为**持续事项**（卡片上会显示 ↻ 徽标，右键菜单也能「标记 / 取消持续事项」）。只要它还没完成，**每一期**周报 / 月报都会自动收录它（无视日期）；标记完成后回归普通规则，只出现在它自己那一期。持续事项不参与自动归档。
- **报表收录规则**：默认只收录 **已完成** 与 **持续事项**；其余待办 / 进行中的事项默认不写入报表，可打开设置中的「报表包含其它未完成事项」或周报弹窗顶部的「包含其它未完成」开关放开。
- **自动归档**：已完成的事项自动归档（持续事项除外），支持两种**归档时机**：① **完成后若干天**（默认 30 天 ≈ 一个月，可调 1~180 天）；② **按自然月**（进入下一个自然月后，上个月完成的事项自动归档，本月完成的仍留在看板）。默认不在看板显示，可在侧栏「归档」中查看或恢复；归档时机、归档天数、自动归档开关、是否仍计入报表都可在设置中调整。

## 版本管理与发布

版本号只有一处来源：`version.env`

```
MARKETING_VERSION=1.1.1   # 对外版本号，对应 git tag v1.1.1
BUILD_NUMBER=3            # 每发一版递增
```

`build.sh` 会把它们写进 `Trace.app` 的 `Info.plist`，`package.sh` 用它命名产物（`dist/Trace-1.1.1.dmg`）。

发一版：

```bash
# 1. 改 version.env（如 1.1.2 / 4）
# 2. CHANGELOG.md 顶部补一条 "## [1.1.2] - 2026-xx-xx"
git commit -am "release: v1.1.2"
make release            # = ./release.sh
```

`release.sh` 会依次：检查工作区干净、构建打包、打 tag `v1.1.2`、推送到 origin、按 CHANGELOG 段落生成说明，
再用 `gh` 创建 GitHub Release 并上传 `Trace-1.1.2.dmg`、`Trace-1.1.2.zip`、`安装说明.txt`。

依赖 GitHub CLI：`brew install gh && gh auth login`；仓库远程需先配置：
`git remote add origin git@github.com:<用户名>/<仓库名>.git`。

安装包放在 **Releases** 而不是仓库文件里（仓库只存源码，`build/`、`dist/` 已忽略）。
分发链接形如 `https://github.com/<用户名>/<仓库名>/releases/latest`。

## 构建与运行

```bash
./build.sh          # 或 make build  -> 生成 build/Trace.app
make run            # 编译并打开应用
make install        # 编译并安装到 /Applications
make package        # 编译并打包成可分发的 zip + dmg（见下文「打包分发」）
```

只依赖 CommandLineTools（自动挑选与 swiftc 匹配的 SDK），需要 macOS 15+。
产物是 **universal 二进制**（arm64 + x86_64），Apple Silicon 与 Intel Mac 都能跑。

周起始日、周报标题范围（工作周 / 实际条目范围 / 完整周）均可在「设置 → 周报」中调整。

## 打包分发

```bash
make package        # -> dist/Trace-1.1.1.zip、dist/Trace-1.1.1.dmg、dist/安装说明.txt
```

`package.sh` 会自动做三件事：构建 universal 的 `Trace.app` → 签名 → 打包 zip / dmg。

### 情形一：没有 Apple 开发者账号（当前状态）

本机没有 `Developer ID Application` 证书时，脚本使用 **ad-hoc 签名**（`codesign -sign -`）。
可以正常分发，但**对方的 macOS 会拦截**这个未验证的应用，首次打开需要手动放行：

- **右键打开**（最简单）：右键 `Trace.app` → 「打开」→ 弹窗再点「打开」
- **系统设置放行**：「系统设置」→「隐私与安全性」→ 拉到被拦截的提示 → 「仍要打开」
- **命令行放行**（最彻底）：拖到 `/Applications` 后执行
  `xattr -dr com.apple.quarantine /Applications/Trace.app`

是否被拦截取决于文件的来源：浏览器 / 邮件 / 微信下载的文件带 `quarantine` 属性会被拦，
U 盘拷贝或 AirDrop 通常不带、可能直接能开。`dist/安装说明.txt` 已包含上述步骤，可直接发给对方。

### 情形二：有 Apple 开发者账号（对方双击即用，不需要任何手动操作）

需要付费的 Apple Developer Program（$99/年）。流程：

1. 在 <https://developer.apple.com/account/resources/certificates/> 创建
   **Developer ID Application** 证书，导出 `.p12` 并安装到钥匙串：
   ```bash
   security import DeveloperIDApplication.p12 -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign
   ```
2. 在 App Store Connect 创建 **App Store Connect API Key**（或用 Apple ID 密码），
   存成公证用的钥匙串配置：
   ```bash
   xcrun notarytool store-credentials "my-notary" \
     --apple-id "you@example.com" --team-id "XXXXXXXXXX" --password "app-specific-password"
   ```
3. 一条命令完成「构建 → Developer ID 签名 → 公证 → 装订票据 → 打包」：
   ```bash
   NOTARY_PROFILE="my-notary" ./package.sh
   ```
   `SIGN_IDENTITY` 可选，不填则自动选取钥匙串里第一个 Developer ID 身份。

公证（notarization）要求开启 **Hardened Runtime**，脚本已自动加上 `--options runtime`，
并对内层可执行文件与外层 bundle 分别签名。公证成功后执行 `spctl --assess` 应显示 `accepted`。

### 注意

- 接收方需要 **macOS 15 或更高版本**（`LSMinimumSystemVersion = 15.0`）。
- ad-hoc 签名每次编译都会变化，钥匙串条目会校验代码签名，所以升级后旧条目可能读不出来
  （钥匙串项会校验 code signature）。应用已用 `credentials.json` 备份自动恢复，不再要求重填；
  Developer ID 签名后签名稳定，钥匙串条目本身也不会失效。
- 公证要求用 zip / dmg 作为提交物，不能直接提交 `.app`；脚本已用 `ditto --sequesterRsrc` 打包。

## 数据

- 存储位置：`~/Library/Application Support/Trace/data.json`（设置 → 数据中可导出 / 导入 JSON）。
- 记事本的 Markdown 笔记也保存在 `data.json` 中，导出 / 导入数据时一并带上。
- 记事本里「插入图片」的图片存放在 `~/Library/Application Support/Trace/images/`。
- API Key 存放在系统钥匙串（Keychain），并在 `~/Library/Application Support/Trace/credentials.json`（权限 0600）保留一份本机备份：ad-hoc 签名每次编译都变，钥匙串条目会校验签名，升级后读不到时用该备份自动恢复并重新写回钥匙串，不需要手动重填。该备份不写入 `data.json`、也不会被上传。

## 目录结构

```
Resources/
├── Trace.icns             # 应用图标（含 16~1024 全尺寸）
└── Trace-icon.png         # 图标源图（1024×1024）

Sources/
├── App.swift              # 应用入口与菜单命令（Command+Shift+W 周报 / Command+Shift+M 月报）+ 窗口大小/位置记忆
├── Models.swift           # 待办、项目线、设置
├── Store.swift            # 数据仓库与本地持久化
├── DateHelper.swift       # 周/月区间与日期格式化
├── ReportBuilder.swift    # 周报 / 月报生成
├── LLMClient.swift        # AI 月报接口调用 + Keychain
└── Views/                 # 侧边栏、待办列表、周报 / 月报弹窗、记事本与 Markdown 预览、设置
```
