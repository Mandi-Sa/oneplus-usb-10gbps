# oneplus-usb-10gbps

面向 OnePlus / OPLUS 高通 SM8750（`qcom,sun`）设备的 USB 3.2 Gen 2（10Gbps）双向解锁模块，基于 [dahetaoa/xiaomi-usb-10gbps](https://github.com/dahetaoa/xiaomi-usb-10gbps) 的跨内核 kprobe 动态合成架构，针对 OPLUS 设备树（DT）特征与 `dwc3-msm.ko` 编译指令特征进行适配。

**模块作者**：阿菌•未霜  
**模块 ID**：`oneplus_usb_10g`  
**模块名称**：`OnePlus USB 10Gbps Unlocker`

---

## 已验证机型与环境

以下配置已完整实机测试通过（Device 连接电脑 & Host 外接高速设备双向均已验证）：

- **已验证机型**：一加 13 国行版（`PJZ110` / `dodge`，高通骁龙 8 至尊版 `qcom,sun`）
- **已验证环境**：
  - 系统：ColorOS
  - 内核：保留 GKI 模块 ABI（开启 `CONFIG_KPROBES=y`，且 `module_layout` CRC 与 kCFI 同 `/system_dlkm` 模块一致）的内核
  - Root 方案：KernelSU（SukiSU Ultra）
- **已验证功能**：
  - **Device 模式（连接电脑）**：成功协商至 10 Gbps（`super-speed-plus`），ADB 与 MTP 文件传输正常工作
  - **Host / OTG 模式（外接移动固态硬盘）**：成功协商至 10 Gbps（`SuperSpeed Plus Gen 2x1` / `10000` Mbps）并启用 UASP

> [!NOTE]
> 以上仅为作者当前直接完成实测的组合，**不代表未列出的机型、系统或 Root 环境一定无法使用**。本模块采用设备树硬件审计与端侧动态合成机制，未经过实测的环境仍欢迎反馈测试结果。

---

## 兼容性说明（理论支持条件）

本模块不预设“唯一机型白名单”，而是在刷入与每次启动时于手机端执行设备树自检（`audit-dt`）及本机二进制分析。**理论上，满足以下条件的环境均有望兼容：**

1. **硬件与设备树条件**
   - 平台为高通 `qcom,sun` / `qcom,sunp`（SM8750）且存在唯一活跃主控制器 `qcom,dwc-usb3-msm` + `snps,dwc3`
   - 具备有效的高通 QMP SuperSpeed PHY（`qcom,usb-ssphy-qmp` + 初始化序列或校准参数），且包含 OPLUS 设备树特征（`soc` 下存在 `oplus*` 节点或对应机型标识）
   - 物理链路并非仅 USB 2.0 布线，且不存在物理 5Gbps 外置中继芯片（`ps5160` / `tusb522` / `ptn36241` 等 `redriver`）
   - 存在明确软件限速配置（`dwc3` 的 `maximum-speed = "super-speed"` 或 `ssusb` 的 `host-force-gen1` / `qcom,force-gen1`）；若原生已开启 10Gbps，模块会自动跳过并拒绝冗余安装
2. **软件与内核条件**
   - 官方 ColorOS / OxygenOS、其它保留 GKI 模块 ABI 且启用 `CONFIG_KPROBES=y` 的第三方内核
   - KernelSU（含 KernelSU-Next / SukiSU Ultra）、APatch、Magisk 等主流 Root 管理器
   - 如遇不同分支 ROM/内核导致设备树字段或 `dwc3-msm.ko` 编译指令存在差异，可能被审计阶段安全拦截，需结合具体机器日志进一步适配。

---

## 功能特性

- **设备树硬件自检**：刷入与启动时自动解析 `/sys/firmware/devicetree/base`，核验 SoC 平台、USB 控制器、QMP SuperSpeed PHY、外部 5Gbps redriver 及当前限速状态，不符合条件即安全拒绝或跳过。
- **端侧跨内核动态合成**：不内置针对单一内核的预编译 `.ko`，而是在安装及后续 OTA / 换内核后，现场读取本机 `boot` / `vendor_boot` 内核镜像、`dwc3-msm.ko` 与 `/system_dlkm` 中的 GKI 模块 ABI（符号 CRC、kCFI、`struct kprobe` 布局及运行期 `uts.release`），配合 OPLUS 编译器特征识别，动态合成匹配本机的 `usb_10g_otg.ko`。
- **Device + OTG 双向 10Gbps 解锁**：针对设备树 `dwc3` 的 `maximum-speed = "super-speed"` 双角色限速，挂载 4 个零外部符号调用的叶子 `kprobe`（`dwc3_otg_start_host`、`dwc3_resume_work`、`dwc3_gadget_set_speed`、`dwc3_gadget_run_stop`），在驱动协商与恢复阶段将上限提升至 `USB_SPEED_SSP`（10 Gbps）并清除 `DWC3_LLUCTL BIT(10)`（Force Gen1）。
- **启动熔断保护与无痕恢复**：
  - 加载驱动前写入 `ko_boot_guard`，若启动阶段异常或等待 `sys.boot_completed` 超时（>180s），下次开机自动触发 `ko_crash_fuse` 熔断跳过。
  - 支持在 Root 管理器中点击 **Action（操作）** 即时加载/卸载驱动（也可清除熔断标记后重新启用）。
  - 全程启用 `skip_mount`，不修改任何系统分区，禁用或卸载模块后恢复原厂 5Gbps 行为。

---

## 安装与使用

### 刷入模块

1. 从 Releases 获取构建好的 `oneplus-usb-10gbps-*.zip`（或按下方说明自行从源码构建）
2. 在 KernelSU / APatch / Magisk 管理器中选择本地刷入，等待端侧硬件审计与驱动合成完成后重启手机
3. 使用**确认支持 USB 3.2 Gen 2（10Gbps）的数据线**连接电脑 10Gbps 接口或 10Gbps 外置存储设备，在下次插拔握手时即可协商至 `super-speed-plus`（10 Gbps）

### 日常操作与排查

- **即时启停**：在管理器模块卡片中点击 **Action（操作）** 可热加载或热卸载 `usb_10g_otg.ko`（需重新插拔一次 USB 线生效）；若曾触发启动熔断，点击 Action 可清除熔断标记并重试加载。
- **查看状态与日志**：检查 `/data/adb/modules/oneplus_usb_10g/state/` 目录下的 `ko_status` 与 `boot.log`。
- **完整恢复**：在管理器中禁用或卸载模块并重启，即可彻底还原。

---

## 源码构建

模块刷机包内包含一个静态链接的 `aarch64` 端侧合成工具（`bin/usb_10g_ko_synth`）。可在任意具备交叉编译工具链的桌面环境下重新编译打包：

### Windows（PowerShell）

安装 `Zig`（建议 0.14+）与 `Python 3` 后，在仓库根目录运行（已加入 `PATH` 时无需参数；也可通过 `-ZigExe` 或 `$env:ZIG_EXE` 指定路径）：

```powershell
.\scripts\build.ps1
```

### Linux / macOS

安装 `zig`（或 `aarch64-linux-musl-gcc` / `aarch64-linux-gnu-gcc`）与 `python3` 后，在仓库根目录运行：

```bash
./scripts/build.sh
```

构建完成后将在 `dist/` 目录生成 `oneplus-usb-10gbps-<version>.zip` 及其 `.sha256` 校验文件。

---

## 注意事项与免责声明

- 部分高通 SM8750 OPLUS 机型（例如已实测的一加 13）出厂规格为 USB 3.2 Gen 1（5 Gbps），设备树中未附带部分原厂 10Gbps 机型常见的专门眼图校准参数。本模块解除的是软件与驱动层限速，高负载下能否长期稳定运行在 10Gbps，取决于个体主板/尾插排线电气裕量，以及数据线与外设自身的信号质量（劣质或仅支持 5Gbps / 供电不足的线材极易导致无法枚举、掉速或断连）。
- 如在使用中遇到断连、掉盘或稳定性问题，请更换可靠的 10Gbps 认证线材，或通过管理器 **Action** / 卸载模块随时退回原厂 5Gbps 模式。
- 本项目按原样提供，请自行评估风险并做好备份。

---

## 致谢与协议

- 上游架构与模板设计：[dahetaoa/xiaomi-usb-10gbps](https://github.com/dahetaoa/xiaomi-usb-10gbps)
- 本项目沿用 [MIT License](LICENSE) 开源。
