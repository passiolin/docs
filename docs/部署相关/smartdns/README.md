# SmartDNS 香港解析

| 项 | 值 |
| --- | --- |
| SmartDNS | Release48.5(Docker 镜像 `pymumu/smartdns:Release48.5`,build `1.2026.11.20-0153`) |
| 部署机 | `hk-dns`,Ubuntu 20.04.6 LTS,x86_64,964MB 内存 |
| 宿主 DNS | systemd-resolved stub 关闭,`/etc/resolv.conf` 指向 `8.8.8.8` / `1.1.1.1` |
| 家用侧 | OpenWrt 25.12(AX3000),smartdns 48.4,dnsmasq `:53`,smartdns `:6053` |
| 组网 | 家用网关 `100.64.0.6`,hk-dns `100.64.0.2`,tailscale direct |

## 文章索引

| 编号 | 文章 | 内容 | 状态 |
| --- | --- | --- | --- |
| 1 | [香港 SmartDNS 部署与多路解析](1.香港SmartDNS部署与多路解析.md) | 公网/tailnet 监听、九路上游、缓存与测速、宿主 DNS 改造 | 已实测 |
| 2 | [家用路由器接入与分流](2.家用路由器接入与分流.md) | foreign 组切到 hk、静态路由检查、tailnet/公网/DoT 三种写法、回滚 | hk 侧已实测,路由器侧待回家操作 |

## 阅读路径

先看第 1 篇把 hk 侧跑起来,再看第 2 篇改路由器。只想知道路由器怎么改,直接看第 2 篇开头的结论。

## 说明

hk-dns 同时是 tailscale exit node 和 headscale 控制面。家用路由器的国内域名仍由本地 smartdns 解析,只有非国内域名送到 hk-dns;这样国内 CDN 归属不变,国外域名在香港侧完成多上游查询和测速。文中公网地址、域名与主机名用占位符,实际值见部署机。
