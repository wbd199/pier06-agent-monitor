# Zstandard 解压依赖

Pier 06 使用 [Zstandard v1.5.7](https://github.com/facebook/zstd/releases/tag/v1.5.7) 的 [BSD 许可](LICENSE)。来源是 [Agent Speed 1.13.2 的版本记录](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/CZstd/VENDOR.md)及同版本目录中的源文件。该记录给出的上游发布包 SHA-256 为 `eb33e51f49a15e023950cd7825ca74a4a2b43db8354825ac24fc1b7ee09e6fa3`。

`Decoder` 仅保留解码依赖的 10 个 C 文件、相应头文件和 Swift 导入用的 module.modulemap。构建设置位于 [Package.swift](../../Package.swift)，关闭旧格式、汇编和追踪。没有引入压缩器、命令行、线程池或运行时动态库。打包时将许可证写入 Zstandard-LICENSE.txt。

升级时核对版本、上游许可证和最小编译依赖。验证多帧、跨缓冲区、截断和大帧场景，并检查安装包的动态库依赖。
