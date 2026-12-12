# 视频剪辑与后台导出 Demo

入口：**工具 → 视频剪辑**。

## 演示流程

1. 点击“使用示例”，加载随应用附带的 20 秒 720p H.264/AAC 测试视频；也可通过系统相册选择自己的视频，无需申请整个相册的读取权限。
2. 调整开始、结束滑块，选择至少 1 秒的范围。
3. 选择 720p、1080p 或高画质，点击“导出片段”。实际分辨率不超过原视频及系统编码器上限，导出格式为 MP4、H.264 视频及 AAC 音频。
4. 观察截取与编码进度。可取消任务，未完成文件会被清理。
5. 成功后点击“预览成片”，核对内容与实际起止时间；点击“另存为…”通过系统文件选择器保存。

裁剪使用系统 `AVSource / AVDemuxer / AVMuxer`，在独立 N-API 工作线程中执行；编码使用系统 `AVTranscoder`。为使片段能独立解码，起点对齐到选择时刻之后的关键帧，不导出早于所选起点的画面。若区间内没有关键帧，会明确提示扩大范围。音频与画面一起保留，旋转信息和时间戳在封装时处理。

示例视频由 FFmpeg 的测试画面和正弦音测试信号生成，不包含个人视频素材。

## 后台导出权限

本 Demo 的后台任务仅覆盖实际的视频截取、编码和导出。任务结束、失败或取消时，按本次任务 ID 释放；VPN 使用自己的任务生命周期。

依据[华为视频后台导出接入说明](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-video-background-export/)，对应的任务模式为：

- 主类型：`MODE_SPECIAL_SCENARIO_PROCESSING`。
- 子类型：`SUBMODE_MEDIA_PROCESS_NORMAL_NOTIFICATION`。
- ACL 权限：`ohos.permission.KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO`。
- 普通权限：`ohos.permission.KEEP_BACKGROUND_RUNNING`，工程已声明。

代码已接入上述类型、ACL 检查、用户授权弹窗及任务释放。当前默认安装包保留前台导出能力；特殊权限未获取时，“后台导出”开关不可开启，前台导出切至后台会被取消并说明原因。

### 权限获批或获得试用调试 Profile 后

1. 为当前应用申请特殊场景权限，并重新生成包含该权限的调试/发布 Profile，参见[ACL 权限管理](https://developer.huawei.com/consumer/cn/doc/App/agc-help-apply-acl-0000002394212138/)。
2. 在 `entry/src/main/module.json5` 的 `requestPermissions` 中加入：

```json
{
  "name": "ohos.permission.KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO",
  "reason": "$string:video_background_export_reason",
  "usedScene": {
    "abilities": ["EntryAbility"],
    "when": "always"
  }
}
```

3. `EntryAbility.backgroundModes` 已包含 `specialScenarioProcessing`。使用相应 Profile 重新签名并安装。
4. 进入“工具 → 视频剪辑”，开启“后台导出”，点击导出。首次使用需要接受系统后台运行授权。
5. 导出期间切换其他应用，检查系统持续通知；返回后核对进度、预览和实际保存文件。

仅向配置中加入权限名不能获得授权。默认不声明尚未写入 Profile 的 ACL 权限，以便未获批阶段仍能安装、演示真实的前台视频剪辑功能。

## 验证

`scripts/test-video-editor.cjs` 覆盖时间范围与分辨率校验、导出任务资源释放、取消、后台权限拒绝及成功导出后才发布成片等主机逻辑。系统媒体 API 的编码与裁剪结果另需真机验证，主机测试中的系统调用为替身。
