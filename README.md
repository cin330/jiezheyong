# 接着用 (`cin330/jiezheyong`)

[![CI](https://github.com/cin330/jiezheyong/actions/workflows/ci.yml/badge.svg)](https://github.com/cin330/jiezheyong/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/cin330/jiezheyong/blob/main/LICENSE)

手机把截图、链接和代码发给电脑，回到桌前就能从一份待处理列表继续工作。手机只需浏览器，电脑运行一个独立自包含的 MoonBit Native 进程（静态页面与演示样例已编译内嵌，无外部依赖）。

[系统设计](https://github.com/cin330/jiezheyong/blob/main/docs/%E7%B3%BB%E7%BB%9F%E8%AE%BE%E8%AE%A1.md) · [验收与试用记录](https://github.com/cin330/jiezheyong/blob/main/docs/%E9%AA%8C%E6%94%B6%E8%AE%B0%E5%BD%95.md) · [mooncakes.io 文档](https://mooncakes.io/docs/cin330/jiezheyong) · [MIT 许可](https://github.com/cin330/jiezheyong/blob/main/LICENSE)

![接着用，电脑收件箱](https://raw.githubusercontent.com/cin330/jiezheyong/main/docs/inbox.png)

## 快速安装与体验

### 方式一：通过 `mooncakes.io` 安装 CLI

已安装支持 `moonbitlang/core/async` 的 MoonBit 工具链（1.0.0-rc3+）时，可直接全局安装：

```bash
moon install cin330/jiezheyong/cmd/jiezheyong
jiezheyong --demo
```

或在指定私网 IPv4 地址上监听手机端：

```bash
jiezheyong --bind 192.168.1.42
```

启动后在电脑打开 [收件箱](http://127.0.0.1:17860/)，演示模式下打开 [本机模拟手机端](http://127.0.0.1:17861/) 输入电脑显示的六位口令即可体验。

### 方式二：Windows 便携包

下载并解压 `dist\Jiezheyong-windows-x64.zip` 后：

- **本机演示**　双击解压目录的 `demo.cmd`。首次启动会装入一组模拟 PTA 编译错误的材料。点击发送地址，在第二个标签页输入临时口令即可体验手机端。演示只绑定回环地址，独立保存记录。
- **实际收发**　双击解压目录的 `start.cmd`，输入本机连接可信 Wi-Fi 的私有 IPv4 地址，留空则仅可本机访问。电脑打开 [收件箱](http://127.0.0.1:17860/)，用手机浏览器打开页面显示的发送地址，输入六位口令。若浏览器先于服务启动，请刷新页面。
- **结束使用**　电脑右上角开关可单独暂停接收。按控制台里的 Ctrl+C 退出整个程序。只退出浏览器标签页不会关闭服务。

**只在可信局域网发送非敏感资料。** HTTP 传输未加密，口令只用于访问控制。不要开放公网端口。管理页仅限本机，可访问本机服务的程序也能读取该页。

## 从源码构建与运行

使用包含 `moonbitlang/core/async` 的 MoonBit 工具链。本项目验证版本为 `moonc 1.0.0-rc3`、`moon 0.1.20261218`。Windows 原生构建还需 x64 MSVC C++ 工具和 Windows SDK。

```powershell
git clone https://github.com/cin330/jiezheyong.git
Set-Location jiezheyong
moon version --all
moon check --deny-warn --target native
moon check --deny-warn --target wasm
moon test --deny-warn --target native
moon test --deny-warn --target wasm
moon build --release --target native
moon run cmd/jiezheyong --target native -- --demo
```

编译后的独立可执行文件位于 `_build\native\release\build\cmd\jiezheyong\jiezheyong.exe`（Linux / macOS 为 `jiezheyong`），静态页面与演示图片均已内嵌，可在任意工作目录直接启动。

若已装多个 C 编译器，在 VS 开发者环境可用 `$env:MOON_CC = (Get-Command cl.exe).Source` 选择 MSVC。

**生成 Windows 便携包**　在干净的 Windows Git 工作目录运行 `.\scripts\package.ps1`，产物为 `dist\Jiezheyong-windows-x64.zip`。

## 作为 MoonBit 库使用与最小示例

根包 `cin330/jiezheyong` 导出了收件分类、地址白名单、会话限流、20 条容量状态机、原子持久化存储与 HTTP 启动入口，可在其他 MoonBit 项目中复用：

```bash
moon add cin330/jiezheyong
```

运行仓库内置的最小可运行示例（无需手动建库，自动使用临时目录并清理）：

```bash
moon run examples/basic --target native
```

最小调用片段见 [examples/basic/main.mbt](https://github.com/cin330/jiezheyong/blob/main/examples/basic/main.mbt)：

```moonbit
let store = @jiezheyong.Store::new(root, root + "/saved")
store.load()
let item = store.accept(
  @jiezheyong.token(16),
  "text",
  b"https://pintia.cn/problem-sets/994805342720868352",
)
// item.kind == "link", item.host == "pintia.cn"
```

## 三分钟演示

1. 首次本机演示已有样例。要自行复现，从空的正式库开始，在手机端依次提交 [编译错误截图](https://github.com/cin330/jiezheyong/blob/main/examples/compile.png)、`https://pintia.cn/` 和以下内容，最后一次勾选「标为代码」。每次看到保存回执后再发下一条。
2. 在电脑端打开题目、复制完整代码，点截图查看原图，再连点两次「保存到目录」。检查缩进和空行、两个同名文件的序号。示例代码故意少了一个分号。
3. 分别点击「完成」，待处理列表清空。进入「已完成」恢复一条，重启服务后刷新浏览器，检查状态仍在。

```c
#include <stdio.h>
int main(void) {
    int a, b;

    // 读取两个整数
    scanf("%d %d", &a, &b);
    printf("%d\n", a + b)
    return 0;
}
```

## 命令行参数与环境变量

CLI 支持 `--demo`、`--bind <ip>`、`--version`（`-v`）和 `--help`（`-h`）。也可使用环境变量配置（示例见 [config.example.ps1](https://github.com/cin330/jiezheyong/blob/main/config.example.ps1)）：

| 环境变量 | 默认值 | 用途 |
| --- | --- | --- |
| `JZY_BIND` | `127.0.0.1` | 手机端监听地址，固定端口 17861。可改成本机 `10.x`、`172.16–31.x` 或 `192.168.x` 私网地址 |
| `JZY_DATA` | Windows: `%LOCALAPPDATA%/Jiezheyong/data`<br>Linux/macOS: `$XDG_DATA_HOME/jiezheyong/data` 或 `~/.local/share/jiezheyong/data` | 保存索引、实例锁和图片缓存 |
| `JZY_EXPORT` | 同上根目录下的 `saved` | 另存目录，支持设置独立的可写路径 |
| `JZY_DEMO` | `0` | 设为 `1` 时强制回环，改用独立 `demo` 数据与导出目录 |

- 一次一个手机会话，闲置十分钟后重新验证。输错五次暂停验证一分钟。失败时保持手机页面，直接重试原草稿。
- 一次发一条。UTF-8 正文最多 64 KiB，PNG/JPEG 最多 10 MiB。图片做文件签名和大小校验。代码需手动标记，单独的 HTTP(S) 地址识别为链接。
- 待处理与已完成共用 20 条。满额优先移除最早接收的已完成项。全待处理时拒绝新条目。另存文件独立保留。
- 手机无法连接时，检查地址、17861 端口、防火墙及无线网络的设备隔离。禁止互访的网络需先获得许可再更换网络。索引异常时先备份整个数据目录，详见[故障恢复说明](https://github.com/cin330/jiezheyong/blob/main/docs/%E7%B3%BB%E7%BB%9F%E8%AE%BE%E8%AE%A1.md)。

## 自动化验证

- **MoonBit 单元与集成测试（14 项，Native 与 Wasm 双后端通过）**：覆盖分类规则、私网白名单、口令限流、UTF-8 与 PNG/JPEG 签名校验、20 条容量淘汰、磁盘故障与孤立文件拦截、内嵌资源完整性、演示种子以及基于真实 `@http.Server` 的双端隔离与全流程 HTTP 集成测试。
- **GitHub Actions CI**：在 Ubuntu、macOS、Windows 三平台自动运行 `moon check --deny-warn`、`moon test --deny-warn`、`moon build --release --target native`、最小示例、`moon fmt`、`moon info` 及资源内嵌一致性校验。
- **浏览器端到端测试**：另需 Node.js、Playwright 和 Chromium。先关闭占用 17860、17861 的服务，完成上述 Release 构建后执行：

```powershell
npm install --no-save --package-lock=false --prefix .tools/browser playwright@1.63.0
$env:NODE_PATH = (Resolve-Path .tools/browser/node_modules).Path
.\.tools\browser\node_modules\.bin\playwright.cmd install chromium
node tests/browser.cjs _build/native/release/build/cmd/jiezheyong/jiezheyong.exe
```

修改 `web/` 或 `examples/compile.png` 后，运行 `python scripts/embed_assets.py` 即可重新生成 `assets.mbt`。

自动化记录来自同一台电脑上的测试环境。实体手机和现有工具的三轮计时仍待进行，见[验收记录](https://github.com/cin330/jiezheyong/blob/main/docs/%E9%AA%8C%E6%94%B6%E8%AE%B0%E5%BD%95.md)。

## 技术与来源

项目使用 [MoonBit Core](https://github.com/moonbitlang/core) 提供的 async、HTTP、文件系统和 URL 解析能力，标准库采用 Apache-2.0，发行包附许可与声明。两个页面均使用原生 HTML、CSS 和 JavaScript，无外部 CDN。矢量插画与示例页面随项目提供。[LocalSend](https://github.com/localsend/localsend) 和 [PairDrop](https://github.com/schlagmichdoch/PairDrop) 用于对照试用，未移植其代码。

项目按 [MoonBit 线上开源黑客松](https://moonbitlang.github.io/Hackathon2026/) 的公开要求组织。AI 辅助设计、编码、测试和文档整理，参赛者需自行掌握技术选择并核实实际效果。
