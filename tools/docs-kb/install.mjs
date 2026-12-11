#!/usr/bin/env node
// 把 docs-kb 注册到 ZCode 用户级配置，所有工作区自动可用。
// 用法：
//   node tools/docs-kb/install.mjs            写入/更新配置
//   node tools/docs-kb/install.mjs --dry-run  只打印结果，不写文件
//   node tools/docs-kb/install.mjs --remove   删除配置项

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, "..", "..");
const SERVER = path.join(HERE, "server.mjs");
const CONFIG = process.env.ZCODE_CONFIG || path.join(os.homedir(), ".zcode", "cli", "config.json");
const SERVER_KEY = "docs-kb";

const argv = new Set(process.argv.slice(2));
const dryRun = argv.has("--dry-run");
const remove = argv.has("--remove");

if (!fs.existsSync(SERVER)) {
  console.error(`server.mjs 不存在：${SERVER}`);
  process.exit(1);
}

let config = {};
if (fs.existsSync(CONFIG)) {
  try {
    config = JSON.parse(fs.readFileSync(CONFIG, "utf8"));
  } catch (err) {
    console.error(`配置不是合法 JSON：${CONFIG}\n${err.message}`);
    process.exit(1);
  }
}

if (remove) {
  if (config.mcp && config.mcp.servers) {
    delete config.mcp.servers[SERVER_KEY];
    if (Object.keys(config.mcp.servers).length === 0) delete config.mcp.servers;
    if (Object.keys(config.mcp).length === 0) delete config.mcp;
  }
} else {
  config.mcp = config.mcp || {};
  config.mcp.servers = config.mcp.servers || {};
  config.mcp.servers[SERVER_KEY] = {
    type: "stdio",
    command: process.execPath,
    args: [SERVER],
    env: { DOCS_KB_ROOT: REPO_ROOT },
    timeoutMs: 60000,
  };
}

const output = `${JSON.stringify(config, null, 2)}\n`;

if (dryRun) {
  process.stdout.write(output);
  process.exit(0);
}

fs.mkdirSync(path.dirname(CONFIG), { recursive: true });
if (fs.existsSync(CONFIG)) {
  const stamp = new Date().toISOString().replace(/[:.]/g, "-");
  const backup = `${CONFIG}.bak-${stamp}`;
  fs.copyFileSync(CONFIG, backup);
  console.log(`已备份：${backup}`);
}
fs.writeFileSync(CONFIG, output);

if (remove) {
  console.log(`已从 ${CONFIG} 移除 ${SERVER_KEY}。`);
} else {
  console.log(`已写入 ${CONFIG}`);
  console.log(`server: ${SERVER}`);
  console.log(`root:   ${REPO_ROOT}`);
  console.log("重启 ZCode 后，在 Settings → MCP 确认 docs-kb 为 connected。");
}
