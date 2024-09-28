# raptor-lake-check

[English](README.md)

一个只读的 Windows PowerShell 脚本，用来收集与 Intel 第 13/14 代桌面处理器不稳定问题（Vmin Shift instability）相关的信号：CPU 型号、当前加载的微码版本、BIOS 版本，以及 WHEA / 蓝屏事件。脚本会输出一段摘要，也可以生成一份 Markdown 报告，方便附在售后工单里。

它不会修改 BIOS 设置、电压或频率，也无法判断一颗 CPU 是否已经损坏。

## 背景

2024 年 Intel 调查了第 13、14 代桌面处理器的稳定性投诉：游戏和专业软件崩溃、解压报错、WHEA 错误。Intel 将 Vmin Shift 不稳定归因于微码算法发出了偏高的电压请求，并通过主板 BIOS 更新分批推送缓解措施：

- 2024 年 6 月：微码 0x125，针对 eTVB 行为的初步缓解。
- 2024 年 8 月：微码 0x129，把电压请求上限压到 1.55 V，同时盒装第 13/14 代处理器保修延长两年。
- 2024 年 9 月：微码 0x12B，合并此前修复，并处理空闲和轻负载下的偏高电压请求。

Intel 同时建议在 BIOS 中加载 "Intel Default Settings"。这个工具把这些信号汇总出来，方便你判断是否还缺一次 BIOS 更新。

## 检查内容

- CPU 型号、核心与线程数，以及是否在 Intel 公布的潜在受影响桌面处理器列表中。
- 当前加载的微码版本（读取注册表处理器设备键下的 `Update Revision`），并与 0x125 / 0x129 / 0x12B 对比。
- 通过 SMBIOS 读取的 BIOS 版本和发布日期。
- 最近 N 天的 WHEA-Logger 事件（ID 17、18、19、47）、蓝屏事件（ID 1001，WER-SystemErrorReporting）和 Kernel-Power 41 事件。
- 可选的观察模式：脚本运行期间你自己用 y-cruncher、OCCT 等工具做压力测试，结束后报告这段时间内新增了多少条 WHEA 和蓝屏事件。

## 环境要求

- Windows 10 或 Windows 11
- Windows PowerShell 5.1 或 PowerShell 7+
- 默认的只读报告不需要管理员权限；以管理员身份运行可以避免偶发的日志读取失败。

## 用法

```powershell
# 默认检查最近 30 天，输出控制台摘要
powershell -ExecutionPolicy Bypass -File .\raptor-lake-check.ps1

# 扩大时间范围并生成 Markdown 报告
powershell -ExecutionPolicy Bypass -File .\raptor-lake-check.ps1 -Days 60 -ReportPath .\report.md

# 观察模式：看到提示后开始你的压力测试，脚本统计新增事件
powershell -ExecutionPolicy Bypass -File .\raptor-lake-check.ps1 -WatchMinutes 15

# 输出 JSON
powershell -ExecutionPolicy Bypass -File .\raptor-lake-check.ps1 -Json
```

未发现风险信号时退出码为 `0`；如果 CPU 在受影响列表中且微码版本过旧，或者发现了 WHEA / 蓝屏事件，退出码为 `1`。

## 项目结构

```
raptor-lake-check/
  raptor-lake-check.ps1        入口脚本
  lib/RaptorLakeCheck.psm1     检查、评估与报告生成
  data/affected-models.json    型号列表与微码阈值
  docs/rma-evidence.md         售后申请需要准备的材料
```

## 局限

- 微码版本来自注册表里当前加载的处理器修订号，只有刷完 BIOS 并重启后才会变化，部分系统上读不到这个值。
- WHEA 事件可能来自内存、硬盘、PCIe 设备或固件，不一定是 CPU。出现 WHEA 不等于 CPU 有问题。
- Kernel-Power 41 只说明上次关机不正常，和这个问题没有直接对应关系。
- 观察模式本身不产生负载，仍需要你自己运行压力测试。
- 型号列表和微码阈值是 Intel 2024 年 9 月说明的快照，保存在 `data/affected-models.json`。用于保修申请前请核对 Intel 当前文档。

## 许可

MIT
