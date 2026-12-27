# 接着用 (`cin330/jiezheyong`)

[![CI](https://github.com/cin330/jiezheyong/actions/workflows/ci.yml/badge.svg)](https://github.com/cin330/jiezheyong/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/cin330/jiezheyong/blob/main/LICENSE)

基于 **MoonBit 1.0** 编写的零第三方依赖局域网「手机 → 电脑」收件箱与生态基础工具包。手机端只需浏览器即可扫码直连，把报错截图、题目链接与代码片段发送到电脑端同一份待处理列表；电脑端运行一个自包含的 MoonBit Native 单二进制进程（静态网页与演示素材均已编译内嵌，无外部依赖）。

除端到端收件箱应用外，本项目内置 **4 个零依赖、支持 Native 与 Wasm 双后端的纯 MoonBit 可复用子包**：

| 模块 / 子包 | 核心能力 | 复用场景 |
| --- | --- | --- |
| `cin330/jiezheyong` | 收件分类、私网绑定白名单、6 位口令限流会话、20 条容量淘汰状态机、v1/v2 原子持久化存储、SSE 实时推送双端 HTTP 服务 | 局域网工具、嵌入式本地 Web 服务 |
| `cin330/jiezheyong/qrcode` | 纯 MoonBit ISO/IEC 18004 二维码编码器：$GF(2^8)$ Reed-Solomon 纠错、V1–V10、BCH(15,5)/BCH(18,6)、8 掩码四规则惩罚评分、SVG/终端半块渲染与反解校验 | CLI/Web 扫码登录、离线二维码生成 |
| `cin330/jiezheyong/imgcheck` | 纯 MoonBit PNG（RFC 2083 逐块 CRC-32、IHDR/PLTE/IDAT/pHYs/IEND）与 JPEG（ITU-T T.81 SOF0/SOF2/SOS/EOI、EXIF 大小端方向、JFIF DPI）结构解析与像素炸弹防御 | 文件上传安全校验、图片元信息提取 |
| `cin330/jiezheyong/highlight` | 纯 MoonBit 9 语言启发式识别（C/C++/MoonBit/Python/Java/JS/Rust/Shell/JSON）、多行状态机无损词法高亮器、防 XSS HTML 与 ANSI 终端渲染及缩进指标分析 | 文档/静态站生成、终端代码预览、代码分析 |
| `cin330/jiezheyong/archive` | 纯 MoonBit FIPS 180-4 SHA-256、IEEE CRC-32、RFC 1951 LZ77/Fixed-Huffman DEFLATE 压缩与全块型（Stored/Fixed/Dynamic）INFLATE 解压、PKWARE ZIP 读写与 ZipSlip 防护、Markdown+SHA-256 归档导出 | 零依赖 ZIP 打包解压、校验和归档、离线导出 |

[系统设计](https://github.com/cin330/jiezheyong/blob/main/docs/%E7%B3%BB%E7%BB%9F%E8%AE%BE%E8%AE%A1.md) · [验收与试用记录](https://github.com/cin330/jiezheyong/blob/main/docs/%E9%AA%8C%E6%94%B6%E8%AE%B0%E5%BD%95.md) · [mooncakes.io 文档](https://mooncakes.io/docs/cin330/jiezheyong) · [MIT 许可](https://github.com/cin330/jiezheyong/blob/main/LICENSE)

![接着用，电脑收件箱](https://raw.githubusercontent.com/cin330/jiezheyong/main/docs/inbox.png)

## 快速安装与使用

### 方式一：通过 `mooncakes.io` 安装 CLI

已安装 MoonBit 工具链（`moonc >= 1.0.0-rc3`）时，可直接全局安装：

```bash
moon install cin330/jiezheyong/cmd/jiezheyong
jiezheyong --demo
```

或在指定私网 IPv4 地址上监听，并在终端打印可扫描二维码：

```bash
jiezheyong serve --bind 192.168.1.42 --qr
```

常用 CLI 子命令：

```bash
jiezheyong serve --demo                      # 隔离回环演示模式（含 PTA 样例）
jiezheyong list --pending                    # 在终端列出待处理记录并 ANSI 语法高亮
jiezheyong export archive.zip                # 打包导出标准 ZIP + Markdown + SHA-256 清单
jiezheyong inspect examples/compile.png      # 校验 PNG/JPEG 结构、CRC-32、分辨率、EXIF 与 SHA-256
jiezheyong inspect model.mbt                 # 识别代码语言、分析缩进指标并输出终端高亮预览
jiezheyong qr "http://192.168.1.42:17861/"   # 生成终端或 --svg 文件二维码
jiezheyong verify                            # 校验本地索引、图片完整性和孤立缓存
jiezheyong doctor                            # 检查目录、端口与配置状态
```

### 方式二：Windows 便携包

解压 `dist\Jiezheyong-windows-x64.zip` 后：

- **本机演示**：双击 `demo.cmd`，电脑打开 [收件箱](http://127.0.0.1:17860/)，点击发送地址或扫码进入 [本机模拟手机端](http://127.0.0.1:17861/)，输入六位临时口令即可体验。
- **实际收发**：双击 `start.cmd`，输入本机可信局域网私有 IPv4 地址，用手机扫码或打开地址并输入口令。
- **实时同步与归档**：电脑端通过 SSE（`/events`）实时更新，支持关键词搜索、一键另存截图与一键导出 `.zip` 归档（内含 Markdown 笔记与 SHA-256 校验清单）。

**只在可信局域网发送非敏感资料。** 首版 HTTP 明文传输，口令仅用于访问控制，请勿开放公网端口。

## 作为 MoonBit 库使用（可执行文档测试）

添加依赖：

```bash
moon add cin330/jiezheyong
```

下面示例直接由 `moon test` 编译并执行校验：

```mbt check
///|
test "README end-to-end library showcase" {
  // 1. Content classification & private IPv4 allowlist
  assert_eq(
    @jiezheyong.classify("https://pintia.cn/problem-sets/42", false),
    ("link", "pintia.cn"),
  )
  assert_eq(@jiezheyong.classify("https://pintia.cn/", true), ("code", ""))
  assert_true(@jiezheyong.allow_bind("192.168.1.42"))
  assert_false(@jiezheyong.allow_bind("0.0.0.0"))

  // 2. Full PNG structural inspection (RFC 2083 CRC-32 + IHDR dimensions)
  let info = @jiezheyong.inspect_image(@jiezheyong.demo_image())
  assert_eq(info.width, 580)
  assert_eq(info.height, 230)

  // 3. Single-session pairing with throttle & timeout
  let pairing = @jiezheyong.Pairing::new()
  let session = pairing.login(pairing.pin(), 1000L)
  pairing.authorize(session, 2000L)
}
```

也可以直接运行覆盖全部 4 个子包的最小示例：

```bash
moon run examples/basic --target native
```

## 从源码构建与测试

要求 `moonc >= 1.0.0-rc3`（包含 `moonbitlang/core/async`）；Windows 原生构建需 x64 MSVC C++ 工具与 Windows SDK：

```powershell
git clone https://github.com/cin330/jiezheyong.git
Set-Location jiezheyong
moon version --all
moon check --deny-warn --target native
moon check --deny-warn --target wasm
moon test --deny-warn --target native
moon test --deny-warn --target wasm
moon test --deny-warn --target native --release
moon build --release --target native
moon run cmd/jiezheyong --target native -- --demo
```

独立编译产物位于 `_build\native\release\build\cmd\jiezheyong\jiezheyong.exe`（Linux / macOS 为 `jiezheyong`），静态网页与演示截图已编译内嵌，可在任意工作目录启动。

**生成 Windows 便携包**：在干净的 Git 目录运行 `.\scripts\package.ps1`，产物为 `dist\Jiezheyong-windows-x64.zip`。修改 `web/` 或 `examples/compile.png` 后运行 `python scripts/embed_assets.py` 同步 [assets.mbt](https://github.com/cin330/jiezheyong/blob/main/assets.mbt)。

## 环境变量与约束

| 环境变量 | 默认值 | 用途 |
| --- | --- | --- |
| `JZY_BIND` | `127.0.0.1` | 手机端监听私网 IPv4（`10.x`、`172.16–31.x`、`192.168.x` 或 `127.0.0.1`） |
| `JZY_DATA` | Windows: `%LOCALAPPDATA%/Jiezheyong/data`<br>Linux/macOS: `$XDG_DATA_HOME/jiezheyong/data` 或 `~/.local/share/jiezheyong/data` | 索引 `index.json`、实例锁与图片缓存 |
| `JZY_EXPORT` | 同上根目录下的 `saved` | 截图另存与 ZIP 归档导出目录 |
| `JZY_DEMO` | `0` | 设为 `1` 时强制回环并使用独立 `demo` 目录 |

- 一次仅保留一个手机会话，闲置 10 分钟失效，口令连错 5 次锁定 1 分钟。
- UTF-8 文本上限 64 KiB，PNG/JPEG 图片上限 10 MiB 且执行完整块结构、CRC-32、EXIF 方向与像素炸弹检查（默认上限 16384×16384 / 64M 像素）。
- 待处理与已完成共用 20 条容量，满额优先淘汰最早接收的已完成项；全待处理时返回 `409` 并保留手机端草稿。

## 自动化验证与 CI

- **MoonBit 测试（Native & Wasm 双后端、Debug & Release 全通过）**：覆盖 `qrcode`（ISO 18004 Annex I RS 向量、BCH、V1–V10 与矩阵反解）、`imgcheck`（CRC-32、PNG/JPEG 畸形用例、EXIF 旋转、像素炸弹）、`highlight`（9 语言识别、无损往返、XSS 转义）、`archive`（FIPS 180-4 SHA-256、RFC 1951 DEFLATE/INFLATE、PKWARE ZIP、ZipSlip 防护）以及核心存储、v1 索引升级与真实双端 HTTP/SSE 集成测试。
- **GitHub Actions CI**：在 Ubuntu、macOS、Windows 三平台自动执行 `moon check --deny-warn`、Debug 与 Release 双模式测试、独立二进制构建、CLI 冒烟检查、`moon fmt`、`moon info`、内嵌资源一致性与 `moon package --list`。
- **Playwright 浏览器端到端测试**（在空临时目录启动独立 `jiezheyong.exe`）：

```powershell
node tests/browser.cjs _build/native/release/build/cmd/jiezheyong/jiezheyong.exe
```

## 技术与来源

项目仅依赖 [MoonBit Core](https://github.com/moonbitlang/core)（Apache-2.0），四个核心子包（`qrcode`、`imgcheck`、`highlight`、`archive`）均为零第三方依赖的纯 MoonBit 原创实现。前端双页面使用原生 HTML、CSS 与 JavaScript，无外部 CDN。[LocalSend](https://github.com/localsend/localsend) 和 [PairDrop](https://github.com/schlagmichdoch/PairDrop) 仅用于体验对照，未移植其代码。

本项目按 [MoonBit 线上开源黑客松 2026](https://moonbitlang.github.io/Hackathon2026/) 公开要求开发。
