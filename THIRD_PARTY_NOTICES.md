# 第三方代码说明

## Lyricify Lyrics Helper

`lib/lyrics/qrc_decrypter.dart` 与 `lib/lyrics/qq_lyrics.dart` 中的 QQ 音乐歌词搜索、下载接口、
QRC 解密（QQ 修改版三重 DES + zlib）以及 QRC 时间语义，改编自：

- 项目：[WXRIW/Lyricify-Lyrics-Helper](https://github.com/WXRIW/Lyricify-Lyrics-Helper)
- 参考提交：e875781e2e889d97c3c518fe388decd14805a56f
- Copyright 2023 XY Wang, WXRIW
- 许可证：Apache License 2.0（与本项目相同，全文见 [LICENSE](LICENSE)）

涉及的上游文件：`Providers/Web/QQMusic/Api.cs`、`Decrypter/Qrc/Decrypter.cs`、`DESHelper.cs`、
`Parsers/QrcParser.cs`、`Helpers/OffsetHelper.cs`。

本项目的 Dart 版本经由作者此前的 Python 改编版（astrbot_plugin_163music）移植，
并非直接分发上游 C# 源码。歌曲版本识别与置信度判定来自该 Python 版本。
测试中的加密样本由上游算法独立编译后生成，不包含账号信息或完整歌词。

## 听歌识曲指纹算法（ncm-afp）

`android/app/src/main/assets/afp/afp.js` 与 `afp.wasm.js` 由 [mos9527/ncm-afp](https://github.com/mos9527/ncm-afp) 整理，其中的 WASM 指纹算法来自网易云音乐官方 Chrome 扩展（https://fn.music.163.com/g/chrome-extension-home-page-beta/）。

## just_audio

`third_party/just_audio/` 是 just_audio 0.10.6 的副本，安卓端加了输出位深、重采样、
输出设备的配置钩子（改动见 `third_party/just_audio/NOTICE_X_MUSIC.md`）。

- 项目：[ryanheise/just_audio](https://github.com/ryanheise/just_audio)
- 许可证：MIT（全文见 `third_party/just_audio/LICENSE`）

## FFmpeg 音频解码扩展（Android 山灵版）

山灵版通过 Maven Central 依赖 [Jellyfin 的 Media3 FFmpeg 扩展](https://github.com/jellyfin/jellyfin-androidx-media)。
使用的构件为 `org.jellyfin.media3:media3-ffmpeg-decoder:1.6.1+2`，
其发布元数据标注的许可证为 [GPL-3.0](https://www.gnu.org/licenses/gpl-3.0.html)。
