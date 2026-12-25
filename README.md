# 接着用

手机把截图、链接和代码发给电脑，回到桌前就能从一份待处理列表继续工作。手机只需浏览器，电脑运行一个 MoonBit Native 进程。

[系统设计](docs/系统设计.md) · [验收与试用记录](docs/验收记录.md) · [项目计划书](接着用-项目计划书.md) · [MIT 许可](LICENSE)

![接着用，电脑收件箱](docs/inbox.png)

## 快速体验

已有 Windows x64 压缩包时，先完整解压，保留 `inbox.exe`、`web` 和 `examples` 的相对位置。从 GitHub 下载的源码需先按下一节构建。

- **本机演示**　双击解压目录的 `demo.cmd`。首次启动会装入一组模拟 PTA 编译错误的材料。点击发送地址，在第二个标签页输入临时口令即可体验手机端。演示只绑定回环地址，独立保存记录。
- **实际收发**　双击解压目录的 `start.cmd`，输入本机连接可信 Wi-Fi 的私有 IPv4 地址，留空则仅可本机访问。电脑打开 [收件箱](http://127.0.0.1:17860/)，用手机浏览器打开页面显示的发送地址，输入六位口令。若浏览器先于服务启动，请刷新页面。
- **结束使用**　电脑右上角开关可单独暂停接收。按控制台里的 Ctrl+C 退出整个程序。只退出浏览器标签页不会关闭服务。

**只在可信局域网发送非敏感资料。** HTTP 传输未加密，口令只用于访问控制。不要开放公网端口。管理页仅限本机，可访问本机服务的程序也能读取该页。

## 从源码构建

使用包含 `moonbitlang/core/async` 的 MoonBit 工具链。本项目验证版本为 moonc 1.0.0-rc3、moon 0.1.20261218。Windows 原生构建还需 x64 MSVC C++ 工具和 Windows SDK。以下命令在项目根目录、已加载编译器环境的 PowerShell 中运行。

```powershell
git clone https://github.com/cin330/jiezheyong.git
Set-Location jiezheyong
moon version --all
moon check --target native
moon test --target native
moon build --release --target native
$env:JZY_DEMO = '1'
.\_build\native\release\build\inbox.exe
```

从源码直接启动后，打开 [电脑端](http://127.0.0.1:17860/) 和 [本机模拟手机端](http://127.0.0.1:17861/)。程序按工作目录读取静态资源。若已装多个 C 编译器，在 VS 开发者环境可用 `$env:MOON_CC = (Get-Command cl.exe).Source` 选择 MSVC。仅验证规则时也可运行 `moon test --target wasm`。

**生成便携包**　在干净的 Windows Git 工作目录运行 `.\scripts\package.ps1`。产物为 `dist\Jiezheyong-windows-x64.zip`，包含程序、静态资源、源码、测试、示例和许可。源码目录下的两个 CMD 文件用于打包，解压后与程序放在一起使用。

## 三分钟演示

1. 首次本机演示已有样例。要自行复现，从空的正式库开始，在手机端依次提交 [编译错误截图](examples/compile.png)、`https://pintia.cn/` 和以下内容，最后一次勾选「标为代码」。每次看到保存回执后再发下一条。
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

## 配置和限制

正常运行示例见 [config.example.ps1](config.example.ps1)。在源码目录运行时将最后一行的程序路径换成上文构建产物的路径。

| 环境变量 | 默认值 | 用途 |
| --- | --- | --- |
| JZY_BIND | 127.0.0.1 | 手机端监听地址，固定端口 17861。可改成本机 10.x、172.16–31.x 或 192.168.x 私网地址 |
| JZY_DATA | %LOCALAPPDATA%/Jiezheyong/data | 保存索引、实例锁和图片缓存 |
| JZY_EXPORT | %LOCALAPPDATA%/Jiezheyong/saved | 另存目录，支持设置独立的可写路径 |
| JZY_DEMO | 0 | 设为 1 时强制回环，改用 Jiezheyong/demo 下的独立数据与导出目录 |

- 一次一个手机会话，闲置十分钟后重新验证。输错五次暂停验证一分钟。失败时保持手机页面，直接重试原草稿。
- 一次发一条。UTF-8 正文最多 64 KiB，PNG/JPEG 最多 10 MiB。图片做文件签名和大小校验。代码需手动标记，单独的 HTTP(S) 地址识别为链接。
- 待处理与已完成共用 20 条。满额优先移除最早接收的已完成项。全待处理时拒绝新条目。另存文件独立保留。
- 手机无法连接时，检查地址、17861 端口、防火墙及无线网络的设备隔离。禁止互访的网络需先获得许可再更换网络。索引异常时先备份整个数据目录，详见[故障恢复说明](docs/系统设计.md)。

## 自动化验证

MoonBit 测试覆盖核心规则与磁盘故障。浏览器测试另需 Node.js、Playwright 和 Chromium。先关闭占用 17860、17861 的服务，完成上述 Release 构建后执行以下命令。

```powershell
npm install --no-save --package-lock=false --prefix .tools/browser playwright@1.63.0
$env:NODE_PATH = (Resolve-Path .tools/browser/node_modules).Path
.\.tools\browser\node_modules\.bin\playwright.cmd install chromium
node tests/browser.cjs _build/native/release/build/inbox.exe
```

自动化记录来自同一台电脑上的两个浏览器页面。实体手机和现有工具的三轮计时仍待进行，见[验收记录](docs/验收记录.md)。

## 技术与来源

项目使用 [MoonBit Core](https://github.com/moonbitlang/core) 提供的 async、HTTP、文件系统和 URL 解析能力，标准库采用 Apache-2.0，发行包附许可与声明。两个页面均使用原生 HTML、CSS 和 JavaScript，无外部 CDN。矢量插画与示例页面随项目提供。[LocalSend](https://github.com/localsend/localsend) 和 [PairDrop](https://github.com/schlagmichdoch/PairDrop) 用于对照试用，未移植其代码。

项目按 [MoonBit 线上开源黑客松](https://moonbitlang.github.io/Hackathon2026/) 的公开要求组织。AI 辅助设计、编码、测试和文档整理，参赛者需自行掌握技术选择并核实实际效果。
