# 证书签发与同步(acme.sh)

`example.com` 与 `*.example.com` 的证书由 10.0.0.10 上的 acme.sh 统一签发,DNS-01 走阿里云,续期后同步到三台 nginxWebUI 和阿里云 CDN。

> - **环境**:Ubuntu 24.04 / acme.sh v3.1.8 / Let's Encrypt / EC P-384
> - **证书**:`example.com` + `*.example.com`,90 天有效期
> - **续期**:cron 每 6 小时检查,ARI 窗口在到期前约 30 天
> - **同步目标**:三台 nginxWebUI(10.0.0.11、10.0.0.12、10.0.0.13:2222)、`web.example.com` CDN

## 文章索引

| 编号 | 文章 | 内容 | 状态 |
| --- | --- | --- | --- |
| 1 | [acme.sh 安装与 DNS 签发](1.acme.sh安装与DNS签发.md) | 安装、`dns_ali`、staging → 生产、CNAME 冲突 | 实测 |
| 2 | [证书同步与部署](2.证书同步与部署.md) | `sync-all.sh`、三台 nginxWebUI、CDN 绑定、飞书 | 实测 |
| 3 | [续期机制与故障排查](3.续期机制与故障排查.md) | cron、ARI、cert-monitor 阈值、排障表 | 实测 |
| 4 | [dev-web 的 CDN 接入与缓存配置](4.dev-web的CDN接入与缓存配置.md) | 加速域名、回源 Host、缓存规则、301 排障 | 实测 |

## 阅读路径

- **从零签发**:1 → 2 → 3;
- **只看 CDN 接入**:4;
- **接手排障**:3 的排障表 → 2 的同步流程 → 1 的签发参数。

## 这个目录在讲什么

证书的签发、续期和分发是一条链:10.0.0.10 用 DNS-01 签通配证书,acme.sh cron 到点续期,`sync-all.sh` 把新证书推到三台 nginxWebUI 和阿里云 CDN,结果发飞书卡片。第 4 篇是 dev-web 这个具体 CDN 域名的接入记录。
