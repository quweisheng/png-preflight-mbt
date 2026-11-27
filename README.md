# png-preflight-mbt

面向在线征稿的静态 PNG 预检工具。投稿者可以在本机核对宽高、文件大小和四类常见附加信息，再将清理后的候选文件与原图比对。项目以 MoonBit 实现，命令行使用 Node.js 读写文件。

## 快速运行

安装 [MoonBit 工具链](https://www.moonbitlang.com/download/)和 Node.js，从仓库根目录运行下面的命令。开发测试使用 MoonBit CLI 0.1.20261126 与 Node.js 24。示例图只有两个像素，包含透明度、颜色配置、普通文字、压缩文字、国际文字与 EXIF 块。

```sh
moon run cmd/main --target js -- check examples/poster.png --size 2x1 --max-bytes 1024
moon run cmd/main --target js -- strip examples/poster.png -o delivery.png
moon run cmd/main --target js -- check delivery.png --no-metadata --size 2x1
moon run cmd/main --target js -- verify examples/poster.png delivery.png
```

第一条命令应报告 3 个文字块、1 个 EXIF 块。清理过的副本应报告 0 个可移除块。最后一条命令比较整份文件，能发现在清理后重新编码像素或丢失颜色配置等改动。`strip` 要求输出文件尚不存在，可换用新文件名重复演示。

## 三条命令

- `check` 在不输出元数据正文的前提下，列出图像尺寸和附加信息，可按投稿方要求核对尺寸、字节上限和元数据限制。
- `strip` 从副本中清除文字和 EXIF 块，保留原图以及像素、色彩、透明度等其他块。
- `verify` 将待提交副本与原图比对，核验除指定移除的块外，其他数据均逐字节保留。

支持范围为普通静态 PNG。文件本身拍到或画出的身份信息，以及私有块中自定义编码的数据，需要投稿者另行检查。本工具检查容器，不负责解码、鉴别或修复损坏的图像像素。

项目说明及验收用例见 [PROPOSAL.md](PROPOSAL.md)。

## 本地验证

```sh
moon test --target js
python tests/test_cli.py
```

第一条验证容器解析、块顺序和清理。第二条使用 Python 3 标准库生成样例，通过真实命令行验证规则不符、原图保护、损坏输入、透明像素和清理后的字节内容。

## 参赛说明

本仓库使用了 AI 辅助编写和测试。算法从 PNG 规范实现。解析和清理逻辑位于 `png/png.mbt`，文件读写和参数处理位于 `cmd/main/`。清理器按块类型而非块内文字做判断，因此不会回显备注正文。所有未移除的块保持原字节顺序，这也是 `verify` 可以确定交付副本是否一致的依据。源码使用 [MIT 许可证](LICENSE)。
