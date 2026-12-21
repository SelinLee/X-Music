# X-Music 对 just_audio 的修改

基于 just_audio 0.10.6（MIT 许可，见 LICENSE），只改了安卓端：

- 新增 `android/src/main/java/com/ryanheise/just_audio/OutputConfig.java`：输出位深（16 位 / 32 位浮点）、
  重采样采样率、优先输出设备。
- 新增 `ToInt24PcmAudioProcessor.java`、`HiResAudioSink.java`：24 位整数输出。HiResAudioSink 用反射
  替换 media3 DefaultAudioSink 的 `toIntPcmAvailableAudioProcessors` 字段，升级 media3 时要确认字段名没变。
  `android/proguard-rules.pro` 保留这个字段不被混淆。
- `AudioPlayer.java`：建 ExoPlayer 时用 `OutputConfig` 的音频输出；创建和释放时登记播放器，
  方便切换输出设备时立即生效。

## 山灵版

安卓端将 Media3 模块统一到 1.7.1，启用 FFmpeg 扩展作为后备解码器。
在 M6 Pro (21) 上，系统无法提供 FLAC 解码器时，扩展解码后仍然使用上面的
输出设备和音频格式配置。`XMusicAudio` 日志仅记录已初始化的音频解码器名称。

升级 just_audio 时，需要一并迁移上述改动。
