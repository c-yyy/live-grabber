<p align="center">
  <a href="README.md"><strong>中文</strong></a> ·
  <a href="README-en.md"><strong>English</strong></a>
</p>

# LiveGrabber

A clean, watermark-free video downloader + Live Photo converter built for iPhone.

<p align="center">
  <img src="LiveGrabber/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="160" alt="LiveGrabber App Icon">
</p>

## Introduction

LiveGrabber lets you save your favorite short videos to your iPhone as native **Live Photos** — no login, no ads, unlimited uses.

- Paste a link → the app parses it in the background → pick a video → convert to a Live Photo → save to your album
- You can also import a local video straight from your photo library or files
- The entire conversion runs on-device, protecting your privacy

## Supported Platforms

Xiaohongshu, Weibo, Bilibili, Douyin, Zhihu, Xigua Video, Baidu Tieba, Kuaishou, Instagram, TikTok, Facebook, and more.

> Some platforms may fail to parse depending on network conditions or content restrictions. Try "import a local video" as a fallback.

## Key Features

- **Link parsing**: built-in web parsing flow that automatically extracts image/video direct links
- **Watermark-free download**: grab the original media after parsing
- **Live Photo synthesis**: combine a video with a cover image into a native iPhone Live Photo
- **Local import**: pick a video from your album or files and convert directly
- **Frame strip preview**: a strip of extracted frames under the video for quick content review
- **Bilingual**: the Settings page supports Chinese / English switching

## Tech Stack

- SwiftUI
- AVFoundation
- Photos Framework
- WebKit (built-in parsing)
- iOS 16.0+
- Zero third-party dependencies

## Architecture

- MVVM architecture
- `.xcodeproj` generated with `xcodegen`
- No third-party networking libraries; all requests use native `URLSession`
- Live Photo synthesis runs entirely on-device, with no server relay

## How to Use

1. Copy the link of the video/image you want to save
2. Open LiveGrabber and tap "解析" (Parse) on the home screen
3. After parsing finishes, select a video and tap "转为实况图" (Convert to Live Photo)
4. Once converted, save it to your album

> If parsing fails, use the "从相册/文件选择" (Pick from album/files) option on the home screen to import a local video for conversion.

## Privacy

- No collection of personal information
- No user behavior tracking
- Conversion happens fully on-device
- Parse requests are used only to fetch media direct links

## About the Author

- Author: iccy
- Feedback email: cy_rs7@163.com
- WeChat QR code: see the Settings page inside the app

LiveGrabber is free and ad-free, but server and maintenance costs are high. If you like this project, feel free to support it via the in-app donation.

## License

This is a personal project. Commercial use without authorization is prohibited.
