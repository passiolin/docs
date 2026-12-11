# docs-kb

把本仓库的 `docs/` 注册为 ZCode 的只读知识库：用户级 MCP server，所有工作区启动会话时自动连接。

## 文章索引

| 编号 | 文章 | 内容 |
|------|------|------|
| 1 | [ZCode接入本地文档知识库](1.ZCode接入本地文档知识库.md) | MCP server 结构、三个工具、安装与换机迁移、作用域、排障与卸载 |

## 阅读路径

首次部署从第 1 篇的「安装」节开始；换机器看「换电脑」节；连不上或搜不到看「排障」表。

## 目录中的文件

| 路径 | 作用 |
|------|------|
| `tools/docs-kb/server.mjs` | MCP stdio server，零依赖 |
| `tools/docs-kb/install.mjs` | 写入或移除用户级 ZCode 配置 |
