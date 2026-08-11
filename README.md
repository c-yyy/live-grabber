<p align="center">
  <a href="README.md"><strong>中文</strong></a> ·
  <a href="README-en.md"><strong>English</strong></a>
</p>

# LiveGrabber

一个简洁的无水印视频下载 + Live Photo 转换工具，专为 iPhone 设计。

<p align="center">
  <img src="LiveGrabber/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="160" alt="LiveGrabber App Icon">
</p>

## 简介

LiveGrabber 让你把喜欢的短视频一键保存为 iPhone 的「实况照片」（Live Photo），无需登录、没有广告、不限次数。

- 粘贴链接 → App 后台解析 → 选择视频 → 转换为 Live Photo → 保存到相册
- 也支持从相册或文件直接导入本地视频进行转换
- 整个转换过程在本地完成，保护隐私

## 支持平台

小红书、微博、B站、抖音、知乎、西瓜视频、百度贴吧、快手、Instagram、TikTok、Facebook 等。

> 部分平台受网络环境或内容权限影响，解析可能失败，可尝试「导入本地视频」作为兜底方案。

## 主要功能

- **链接解析**：内置网页解析流程，自动提取图片/视频直链
- **无水印下载**：解析后获取原始媒体资源
- **Live Photo 合成**：将视频与封面图合成为 iPhone 原生 Live Photo
- **本地导入**：支持从相册或文件选择视频直接转换
- **帧平铺预览**：视频下方展示抽帧缩略图，方便快速查看内容
- **中英双语**：设置页支持中文 / English 切换

## 技术栈

- SwiftUI
- AVFoundation
- Photos Framework
- WebKit（内置解析）
- iOS 16.0+
- 零第三方依赖

## 架构

- MVVM 架构
- `xcodegen` 生成 `.xcodeproj`
- 无第三方网络库，所有网络请求使用原生 `URLSession`
- Live Photo 合成在设备本地完成，不经过服务器中转

## 使用说明

1. 复制你想保存的视频/图片链接
2. 打开 LiveGrabber，点击首页「解析」按钮
3. 等待解析完成后，选择视频并点击「转为实况图」
4. 转换完成后保存到相册

> 如果解析失败，可使用首页的「从相册/文件选择」功能导入本地视频进行转换。

## 隐私说明

- 不收集用户个人信息
- 不追踪用户行为
- 转换过程完全在本地完成
- 解析请求仅用于获取媒体直链

## 关于作者

- 作者：iccy
- 反馈邮箱：cy_rs7@163.com
- 微信二维码：见 App 内设置页

LiveGrabber 免费、无广告，但服务器和维护成本较高。如果你喜欢这个项目，欢迎在 App 内赞赏支持。

## 许可证

本项目为个人作品，未经授权禁止用于商业用途。
