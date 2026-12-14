# KoiROSE插件库

为 KoiROSE 提供实用、有趣的扩展插件。

在扩展的订阅源设置中填写完整地址，保留公钥片段。

```text
https://raw.githubusercontent.com/kooooi8708/KoiROSE-Media-Station/subscription/index.json#key=5B9Q4uUtcqZSdFBAx8482U_ZhteN722H8dHO_zRi03g
```

添加订阅后按需安装。已从其他来源安装的插件受来源隔离限制，请在迁移前确认数据有可用备份。用户备注声明支持 Windows 与 Android。语音转文字会使用外部识别服务，自动复读姬会以你的身份发送消息，请按需授权并注意隐私。

## 发布新版本

1. 检查包内 manifest.json 的 id 和 version。已收录插件保留 ID，版本使用递增的三段数字。
2. 在本仓库创建 Release，目标选 main。新建标签，使用完整插件 ID 加上 -v 和版本号。下表是下一版示例。
3. 在说明中填写该插件的更新日志，仅上传一个对应的 .rosex 附件，允许附带源码 ZIP。等待上传完成再正式发布。草稿和预发布不会更新订阅。
4. 在 Actions 查看 Update signed KoiROSE subscription。每次等上一次完成后再发布。成功后刷新订阅源，Raw 缓存可能需要几分钟。失败或遗漏时在 main 手动运行，输入已发布标签。填 verify 仅检查密钥和目录，不发布。

| 插件 | 示例标签 |
|---|---|
| 点歌台 | imw.media-station-v1.5.3 |
| 用户备注 | koi.remark-v1.0.2 |
| 语音转文字 | custom.voice-to-text-v2.0.3 |
| 自动复读姬 | custom.auto-repeater-v1.0.3 |

首次收录其他插件也使用同一规则。旧的 vX.Y.Z 和 media-station-vX.Y.Z 只用于点歌台。发布脚本从包内清单识别插件，保留历史版本，对同版本不同内容或降级拒绝签名。订阅目录与安装包在 subscription 分支。签名私钥仅配置在 Actions Secrets 的 ROSEX_SIGNING_KEY，勿添加到仓库或发布附件。
