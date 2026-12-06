# Lux Meter（iOS 原生实时光度仪）

完全免费的 Windows 端开发 + GitHub Actions 云端编译 + SideStore 脱机自动续签方案，专为小范围（3 台 iPhone）自用打造。

## 核心特性

- **原生光学测光**：通过 `AVFoundation` 锁定物理广角单摄，读取光圈（$N$）、快门（$t$）、ISO 与 `exposureTargetOffset` 实时推算照度（Lux），关闭 HDR/暗光增强确保单调线性。
- **实体光度仪多点校准**：支持前/后摄独立校准。录 1 个点即可线性校准；在暗 / 中 / 亮光下录 2~4 个点自动进行对数域分段插值校准，超出区间按物理线性外推防发散。
- **简洁实用**：实时大字 Lux 读数、实时折线波动图、最小/平均/最大统计（轻点统计区重置）、前后摄切换、锁定当前数值。

---

## 一、云端自动编译与发布（公开库 100% 免费）

1. 在 GitHub 新建一个 **Public（公开）仓库**（例如 `lux-meter`）。
2. 在本目录推送代码到 GitHub：
   ```bash
   git init
   git add .
   git commit -m "feat: initial lux meter app"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/<你的仓库名>.git
   git push -u origin main
   ```
3. 打开 GitHub 仓库 → **Actions** → 选中 **Build Unsigned iOS IPA** → 点击 **Run workflow**（保持默认勾选「同步发布 GitHub Release 并更新 SideStore 订阅源」）。
   - 等待约 2~4 分钟，云端 Mac 会自动编译出 `LuxMeter-unsigned.ipa`，创建 Release，并自动在仓库根目录生成/更新 `sources.json`。
   - 后续修改代码后，推送 `v1.0.1` 标签或再次点击 **Run workflow** 即可推送新版给 3 台手机。

---

## 二、3 台 iPhone 首次安装（每台手机仅需插一次电脑）

> **账号建议**：3 个人各自使用**自己的免费 Apple ID**，避免共用账号互相顶掉证书。SideStore + 本 App 共占 2/3 个免费应用名额。

1. **Windows 准备**：安装苹果官网桌面版 iTunes（非微软商店版）与 [`iloader`](https://github.com/nab138/iloader/releases)。
2. **手机开启开发者模式**：iPhone 打开 `设置 → 隐私与安全性 → 开发者模式` 并重启启用。
3. **安装 SideStore**：将 iPhone 连上 Windows 并点击「信任此电脑」，打开 `iloader` 登录该机主的 Apple ID，一键安装 SideStore（同时会自动写入配对文件 Pairing File）。
4. **信任开发者证书**：iPhone 打开 `设置 → 通用 → VPN与设备管理` 信任自己的 Apple ID。
5. **订阅并安装本 App**：
   - 手机打开 **SideStore** → 底部 **Sources** → 右上角 **+**，填入你的订阅源地址：
     ```text
     https://raw.githubusercontent.com/<你的用户名>/<你的仓库名>/main/sources.json
     ```
   - 在源里找到 **光度仪** 点击安装，之后即可拔掉数据线。

---

## 三、脱离电脑全自动续签（彻底解决 7 天过期）

1. 从 App Store 免费下载 **`LocalDevVPN`**（若国区搜不到，切免费美区账号下载后切回即可）。
2. 打开系统自带 **快捷指令** → 底部 **自动化** → 右上角 **+** → 选择 **特定时间**（建议设为每天凌晨 3:00，选择 **立即运行**，关闭运行前询问）。
3. 编排以下 4 个动作：
   1. `LocalDevVPN`：连接（Connect）
   2. `等待`：15 秒
   3. `SideStore`：Refresh All Apps（刷新所有应用）
   4. `LocalDevVPN`：断开（Disconnect）
4. 只要手机每天连上过 Wi-Fi，就会在后台静默把 7 天倒计时重新刷满，实现长期免手动维护。

---

## 四、用实体光度仪校准（提升精度关键步骤）

1. **物理漫射罩（强烈建议）**：剪一小片普通 **80g 白色 A4 打印纸** 覆盖/轻贴在摄像头上（推荐用前置摄像头，屏幕朝上对着光源边测边看）。白纸起到类似德力西顶部白球的余弦漫射作用，同时防止强光过曝。
2. 打开 App 点击右上角齿轮图标进入 **实体仪校准**。
3. 将手机镜头与实体光度仪探头并排朝向同一光源：
   - **快速校准**：在常用环境光下输入实体仪读数，点「记录点」即可。
   - **全量程高精度校准**：分别在暗光（如 50~100 Lux）、室内（300~1000 Lux）、强光（3000+ Lux）下各录 1 个点，App 会自动分段校准全量程。
4. 前置与后置摄像头的校准数据相互独立、自动本地持久化，更新 App 不会丢失。
