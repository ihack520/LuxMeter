# Lux Meter（iOS 原生摄像头测光实验项目）

> **项目状态：实验结束 / 停止开发**
>
> 本项目旨在验证两件事：
> 1. **零成本、无 Mac 在 Windows 上开发并长期免费运行原生 iOS 应用**（已完全跑通，iPhone 17 Pro Max / iOS 27.0.1 实测通过）。
> 2. **用 iPhone 摄像头替代实体光照度计（Lux）**（因光学物理限制，裸镜无法达到实用精度，已放弃继续开发）。

---

## 一、核心缺点与放弃原因（实测结论）

### 1. 裸镜无法测准环境照度（决定性缺陷）
* **iOS 系统限制**：Apple 不向第三方 App 开放屏幕顶部环境光传感器（ALS）的原始 Lux 接口，只能通过摄像头反推。
* **光学原理硬伤**：没有漫射罩的摄像头是成像设备，测的是视野内物体的**反射亮度**而非落在该平面的**环境照度（Incident Lux）**。视野里多一块白墙还是暗吊顶，读数就会剧烈变化。
* **ISP 干扰**：强光灯珠在画面中过曝截断（顶死 255），同时苹果 ISP 会自动做色调映射与主体/人脸测光，导致真实照度变化无法线性反映到像素均值上。
* **并排实测数据（裸镜 vs 实体光度仪）**：
  * 实体仪 `460 Lux` → App `243 Lux`
  * 实体仪 `462 Lux` → App `143 Lux`（环境照度几乎没变，App 暴跌约 40%）
  * 实体仪 `637 Lux` → App `243 Lux`（环境照度提升近 40%，App 毫无变化）

### 2. 强依赖物理漫射罩，日常使用不便
* 在镜头上盖一张 **80g 白色 A4 打印纸**（充当漫射罩）后，读数确实能立刻稳定（如实体仪 `625 Lux` 时 App 稳定在 `420 Lux` 左右），配合校准后误差可压低。
* 但平贴白纸在大角度斜射（$>50^\circ$）时仍不符合专业白球的余弦校正特性，且每次测光都要额外盖纸/夹漫射罩，体验远不如直接买一台几十元的实体照度计。

### 3. 硬件与免费签名体系的客观门槛
* **无环境温度传感器**：iPhone 无法像实体照度计一样测量真实室温。
* **免费侧载部署有一定门槛**：
  * 免费 Apple ID 证书有效期仅 7 天、每账号最多激活 3 个 App、不支持推送/iCloud 等付费权限；
  * 首次安装需连电脑用 `iloader` 注入配对文件，国内网络环境下需额外处理外区 App Store 下载 `LocalDevVPN`、Anisette 服务器 401/超时及 GitHub 订阅源访问问题；
  * 苹果注册 App ID 时 `appIdName` 仅支持 ASCII 英文/数字，不支持中文应用名。

> **给后续参考者的提示**：本项目 `v1.0.3` / `v1.0.4` 为尝试裸镜测光改用了全画面像素线性均值公式；如果你打算**配合物理漫射罩**继续二次开发，建议将 [LuxMeterEngine.swift](Sources/LuxMeterEngine.swift) 的测光公式回退至 `v1.0.2`（纯硬件曝光参数 $N, t, \text{ISO}, \text{exposureTargetOffset}$ + 0.6s 四分位抗频闪滤波），并保留 `v1.0.4` 的对数最小二乘校准与实时预览框。

---

## 二、已跑通的免费 iOS 原生开发模板（可复用价值）

虽然“裸镜测光”本身被证伪，但本仓库完整跑通了一套 **0 元、无需 Mac、Windows 开发 + 手机脱机自动续签** 的原生 iOS 工程流水线，可直接复用于其他个人/小团队原生 iOS App：

| 环节 | 实现方案 | 文件位置 |
| :--- | :--- | :--- |
| 工程定义 | `XcodeGen` 纯文本配置，免维护 `.xcodeproj` | `project.yml` |
| 云端编译 | GitHub 公开库 `macos-latest` 免费编译未签名 `.ipa` | `.github/workflows/build.yml` |
| 订阅分发 | 自动发布 GitHub Release + 更新 SideStore `sources.json` + 自动清 jsDelivr 缓存 | `.github/scripts/update_sources.py` |
| 首次部署 | Windows 使用 [`iloader`](https://github.com/nab138/iloader/releases) 安装 SideStore 并写入配对文件 | — |
| 脱机续签 | 手机端 `SideStore` + 外区商店 `LocalDevVPN` + iOS 快捷指令每日定时刷新 | — |

---

## 三、复现与部署备忘

1. **云端编译发布**：Fork/推送至 GitHub 公开库 → **Actions** → **Build Unsigned iOS IPA** → 点击 **Run workflow**，约 1 分钟自动产出未签名 `.ipa` 并更新 `sources.json`。
2. **首次装 SideStore**：Windows 装苹果官网版 iTunes 与 `iloader`，手机开启「开发者模式」后连线，用 `iloader` 安装 `SideStore (Stable)` 并确认配对文件写入成功。
3. **订阅安装**：手机开启 `LocalDevVPN`（需外区免费 Apple ID 从 App Store 下载），在 SideStore 登录同一 Apple ID，添加订阅源（国内直连可用 jsDelivr 镜像）：
   ```text
   https://cdn.jsdelivr.net/gh/ihack520/LuxMeter@main/sources.json
   ```
4. **自动续签**：在 iOS「快捷指令 → 自动化」新建每日定时任务（勾选「立即运行」）：`LocalDevVPN 连接` → `等待 15 秒` → `SideStore: Refresh All Apps` → `LocalDevVPN 断开`。
