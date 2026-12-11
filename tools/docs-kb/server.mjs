#!/usr/bin/env node
// docs-kb：把仓库内的文档目录暴露为只读 MCP 知识库。
// 零依赖，Node >= 18；stdio 传输，每行一个 JSON-RPC 消息。
// 优先用 ripgrep 检索；找不到 rg 时退回纯 Node 扫描。

import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import readline from "node:readline";
import { fileURLToPath } from "node:url";

const SERVER_NAME = "docs-kb";
const SERVER_VERSION = "1.0.0";
const HERE = path.dirname(fileURLToPath(import.meta.url));

const ROOT = realpathOrThrow(
  path.resolve(process.env.DOCS_KB_ROOT || path.join(HERE, "..", "..")),
  "DOCS_KB_ROOT",
);
const DOCS_ROOT = (() => {
  const p = path.join(ROOT, "docs");
  return fs.existsSync(p) && fs.statSync(p).isDirectory() ? fs.realpathSync(p) : ROOT;
})();

const MAX_HITS_PER_FILE = 3;
const MAX_OUTPUT_CHARS = 7000;

const TEXT_EXT = new Set([
  ".md", ".markdown", ".mdx", ".txt", ".json", ".jsonc", ".yaml", ".yml", ".toml",
  ".ini", ".conf", ".cfg", ".properties", ".env", ".sh", ".bash", ".zsh", ".py",
  ".js", ".mjs", ".cjs", ".ts", ".tsx", ".jsx", ".go", ".rs", ".java", ".sql",
  ".xml", ".html", ".css", ".service", ".timer", ".rules", ".repo", ".list",
]);
const TEXT_NAMES = new Set([
  "Dockerfile", "Makefile", "Jenkinsfile", "Vagrantfile", "Caddyfile", "Procfile",
]);
const SKIP_DIRS = new Set([".git", "node_modules", "assets", "__pycache__", ".venv", "venv"]);

function realpathOrThrow(p, label) {
  try {
    return fs.realpathSync(p);
  } catch {
    throw new Error(`${label} 不存在或不可访问：${p}`);
  }
}

function findRg() {
  if (process.env.DOCS_KB_DISABLE_RG === "1") return null;
  const candidates = [
    process.env.DOCS_KB_RG,
    "rg",
    "/usr/bin/rg",
    "/usr/local/bin/rg",
    "/opt/homebrew/bin/rg",
    "/opt/ZCode/resources/tools/ripgrep/rg",
  ];
  for (const bin of candidates) {
    if (!bin) continue;
    if (bin.includes("/") && !fs.existsSync(bin)) continue;
    const probe = spawnSync(bin, ["--version"], { encoding: "utf8", timeout: 3000 });
    if (probe.status === 0) return bin;
  }
  return null;
}

const RG = findRg();

function toPosix(p) {
  return p.split(path.sep).join("/");
}

function isTextFile(file) {
  const base = path.basename(file);
  if (TEXT_NAMES.has(base)) return true;
  if (base.startsWith(".") && !base.includes(".")) return true;
  return TEXT_EXT.has(path.extname(base).toLowerCase());
}

function walk(dir, onFile) {
  let entries;
  try {
    entries = fs.readdirSync(dir, { withFileTypes: true });
  } catch {
    return;
  }
  for (const ent of entries) {
    if (SKIP_DIRS.has(ent.name)) continue;
    const full = path.join(dir, ent.name);
    if (ent.isDirectory()) walk(full, onFile);
    else if (ent.isFile()) onFile(full);
  }
}

function clampInt(value, fallback, min, max) {
  const n = Number.parseInt(value, 10);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, n));
}

// 把相对路径解析到 base 内，拒绝绝对路径、越界路径和 .git。
function resolveInside(base, rel) {
  if (typeof rel !== "string" || rel.trim() === "") throw new Error("path 不能为空");
  if (path.isAbsolute(rel)) throw new Error("path 必须是相对仓库根的路径");
  let real;
  try {
    real = fs.realpathSync(path.resolve(base, rel));
  } catch {
    throw new Error(`文件不存在：${rel}`);
  }
  const realBase = fs.realpathSync(base);
  if (real !== realBase && !real.startsWith(realBase + path.sep)) {
    throw new Error(`path 越出仓库范围：${rel}`);
  }
  const parts = path.relative(realBase, real).split(path.sep);
  if (parts.includes(".git")) throw new Error("不允许读取 .git 目录");
  return real;
}

function searchWithRg(query, searchRoot, { regex, caseSensitive }) {
  const args = [
    "--line-number", "--no-heading", "--with-filename", "--color", "never",
    "--no-messages", "--max-columns", "300", "--max-columns-preview",
    "--max-count", String(MAX_HITS_PER_FILE),
  ];
  if (!caseSensitive) args.push("-i");
  if (!regex) args.push("-F");
  args.push("-g", "!**/assets/**");
  args.push("--", query, searchRoot);

  const res = spawnSync(RG, args, { encoding: "utf8", maxBuffer: 16 * 1024 * 1024, timeout: 15000 });
  if (res.error) throw new Error(`rg 启动失败：${res.error.message}`);
  if (res.status === 1) return [];
  if (res.status !== 0) throw new Error((res.stderr || "").trim() || `rg 退出码 ${res.status}`);

  const hits = [];
  for (const line of res.stdout.split("\n")) {
    const m = line.match(/^(.*?):(\d+):(.*)$/);
    if (!m) continue;
    hits.push({ path: toPosix(path.relative(ROOT, m[1])), line: Number(m[2]), text: m[3] });
  }
  return hits;
}

function searchWithNode(query, searchRoot, { regex, caseSensitive }) {
  let test;
  if (regex) {
    const re = new RegExp(query, caseSensitive ? "" : "i");
    test = (s) => re.test(s);
  } else if (caseSensitive) {
    test = (s) => s.includes(query);
  } else {
    const q = query.toLowerCase();
    test = (s) => s.toLowerCase().includes(q);
  }

  const hits = [];
  walk(searchRoot, (file) => {
    if (!isTextFile(file)) return;
    let st;
    try {
      st = fs.statSync(file);
    } catch {
      return;
    }
    if (st.size > 2 * 1024 * 1024) return;
    let text;
    try {
      text = fs.readFileSync(file, "utf8");
    } catch {
      return;
    }
    const rel = toPosix(path.relative(ROOT, file));
    const lines = text.split("\n");
    let n = 0;
    for (let i = 0; i < lines.length && n < MAX_HITS_PER_FILE; i++) {
      if (test(lines[i])) {
        hits.push({ path: rel, line: i + 1, text: lines[i] });
        n++;
      }
    }
  });
  return hits;
}

function runSearch(query, searchRoot, opts) {
  return RG ? searchWithRg(query, searchRoot, opts) : searchWithNode(query, searchRoot, opts);
}

// 整句没命中且含空格时，按词拆开做文件级 AND：每个词都出现的文件才算命中。
function searchHits(query, searchRoot, opts) {
  let hits = runSearch(query, searchRoot, opts);
  if (hits.length > 0 || opts.regex) return hits;
  const terms = [...new Set(query.trim().split(/\s+/).filter(Boolean))];
  if (terms.length < 2) return hits;

  const perTerm = terms.map((t) => runSearch(t, searchRoot, opts));
  if (perTerm.some((list) => list.length === 0)) return [];

  const merged = new Map();
  for (const list of perTerm) {
    for (const h of list) {
      if (!merged.has(h.path)) merged.set(h.path, []);
      merged.get(h.path).push(h);
    }
  }
  const out = [];
  for (const [file, fileHits] of merged) {
    if (perTerm.every((list) => list.some((h) => h.path === file))) out.push(...fileHits);
  }
  return out;
}

function pathMatches(query, searchRoot, existing) {
  const q = query.toLowerCase();
  const out = [];
  walk(searchRoot, (file) => {
    if (!isTextFile(file)) return;
    const rel = toPosix(path.relative(ROOT, file));
    if (!existing.has(rel) && rel.toLowerCase().includes(q)) {
      out.push({ path: rel, line: 0, text: "" });
    }
  });
  return out;
}

function truncate(text, max) {
  const t = text.trim();
  return t.length > max ? `${t.slice(0, max)}…` : t;
}

function formatSearch(query, searchRoot, hits, maxResults) {
  const terms = [...new Set(query.toLowerCase().trim().split(/\s+/).filter(Boolean))];
  const full = query.toLowerCase().replace(/\s+/g, "");
  const byFile = new Map();
  for (const h of hits) {
    let entry = byFile.get(h.path);
    if (!entry) {
      const lowerPath = h.path.toLowerCase();
      const pathTerms = terms.filter((t) => lowerPath.includes(t)).length;
      entry = {
        path: h.path,
        hits: [],
        heading: 0,
        sameLine: 0,
        pathTerms,
        filename: pathTerms === terms.length || (full !== "" && lowerPath.includes(full)),
      };
      byFile.set(h.path, entry);
    }
    const lineText = h.text.toLowerCase();
    if (h.line > 0 && /^\s*#{1,6}\s/.test(h.text)) {
      entry.heading += terms.filter((t) => lineText.includes(t)).length;
    }
    if (terms.length > 1 && terms.every((t) => lineText.includes(t))) entry.sameLine++;
    entry.hits.push(h);
  }

  const score = (x) =>
    x.heading * 2 + x.pathTerms * 2 + (x.filename ? 2 : 0) + x.sameLine * 2 + Math.min(x.hits.length, 3) * 0.5;
  const list = [...byFile.values()].sort((a, b) => score(b) - score(a) || a.path.localeCompare(b.path));

  const shown = list.slice(0, maxResults);
  const scope = toPosix(path.relative(ROOT, searchRoot)) || ".";
  const lines = [`命中 ${list.length} 个文件（显示 ${shown.length} 个；路径相对仓库根，搜索范围 ${scope}）：`];
  shown.forEach((f, i) => {
    const flags = [f.heading > 0 ? "标题命中" : "", f.filename ? "文件名命中" : ""].filter(Boolean);
    lines.push(`${i + 1}. ${f.path}${flags.length ? `（${flags.join("，")}）` : ""}`);
    for (const h of f.hits.slice(0, MAX_HITS_PER_FILE)) {
      lines.push(`   L${h.line}: ${truncate(h.text, 240)}`);
    }
  });
  if (list.length > shown.length) {
    lines.push(`其余 ${list.length - shown.length} 个文件未显示；可用 subdir 收窄范围或换成更精确的 query。`);
  }
  if (list.length === 0) {
    lines.push("没有命中。可换关键词，或确认 subdir 是否在 docs/ 下。");
  } else {
    lines.push("下一步：用 read_doc 读取命中文件的完整内容。");
  }
  const text = lines.join("\n");
  return text.length > MAX_OUTPUT_CHARS ? `${text.slice(0, MAX_OUTPUT_CHARS)}\n…（输出已截断）` : text;
}

function toolSearchDocs(args) {
  const query = typeof args.query === "string" ? args.query.trim() : "";
  if (!query) throw new Error("query 不能为空");
  const maxResults = clampInt(args.max_results, 8, 1, 20);
  const opts = { regex: args.regex === true, caseSensitive: args.case_sensitive === true };
  const searchRoot = args.subdir
    ? resolveInside(DOCS_ROOT, args.subdir)
    : DOCS_ROOT;
  if (!fs.statSync(searchRoot).isDirectory()) throw new Error(`subdir 不是目录：${args.subdir}`);

  const hits = searchHits(query, searchRoot, opts);
  if (hits.length < 3) {
    const existing = new Set(hits.map((h) => h.path));
    hits.push(...pathMatches(query, searchRoot, existing).slice(0, 3));
  }
  return formatSearch(query, searchRoot, hits, maxResults);
}

function toolReadDoc(args) {
  const rel = typeof args.path === "string" ? args.path.trim() : "";
  const full = resolveInside(ROOT, rel);
  const st = fs.statSync(full);
  if (!st.isFile()) throw new Error(`不是文件：${rel}`);
  if (st.size > 8 * 1024 * 1024) throw new Error(`文件过大（${Math.round(st.size / 1024)} KB），拒绝读取`);

  const text = fs.readFileSync(full, "utf8");
  const lines = text.split("\n");
  const total = lines.length;
  const start = clampInt(args.start_line, 1, 1, total);
  const end = clampInt(args.end_line, total, start, total);
  const maxChars = clampInt(args.max_chars, 12000, 1000, 40000);
  const body = lines.slice(start - 1, end).join("\n");
  const truncated = body.length > maxChars;
  const header = `# ${rel}（第 ${start}-${end} 行，共 ${total} 行）`;
  return `${header}\n\n${truncated ? body.slice(0, maxChars) : body}${truncated ? "\n…（输出已截断）" : ""}`;
}

function toolListDocs(args) {
  const searchRoot = args.subdir ? resolveInside(DOCS_ROOT, args.subdir) : DOCS_ROOT;
  if (!fs.statSync(searchRoot).isDirectory()) throw new Error(`subdir 不是目录：${args.subdir}`);
  const files = [];
  walk(searchRoot, (file) => {
    if (isTextFile(file)) files.push(toPosix(path.relative(ROOT, file)));
  });
  files.sort((a, b) => a.localeCompare(b));
  const limit = 500;
  const shown = files.slice(0, limit);
  const scope = toPosix(path.relative(ROOT, searchRoot)) || ".";
  const lines = [`${scope} 下共 ${files.length} 个文本文件${files.length > limit ? `（显示前 ${limit} 个）` : ""}：`];
  lines.push(...shown.map((f) => `- ${f}`));
  return lines.join("\n");
}

const TOOLS = [
  {
    name: "search_docs",
    description:
      "在本地文档知识库（仓库 docs/ 目录）中全文检索，返回命中文件、行号和摘录。回答部署、运维、排障类问题前先用它定位依据；支持中文，默认忽略大小写、按字面匹配。",
    inputSchema: {
      type: "object",
      properties: {
        query: { type: "string", description: "检索词或短语，例如“MySQL 参数基线”" },
        subdir: { type: "string", description: "可选，限定在 docs/ 下的子目录，如“部署相关/mysql”" },
        max_results: { type: "integer", minimum: 1, maximum: 20, description: "最多返回多少个文件，默认 8" },
        regex: { type: "boolean", description: "把 query 当作正则表达式，默认 false（字面匹配）" },
        case_sensitive: { type: "boolean", description: "区分大小写，默认 false" },
      },
      required: ["query"],
      additionalProperties: false,
    },
  },
  {
    name: "read_doc",
    description:
      "读取知识库中一个文本文件的完整内容。path 用 search_docs 返回的相对仓库根路径（如 docs/部署相关/mysql/2.参数基线与配置模板.md），可用 start_line/end_line 分段读。",
    inputSchema: {
      type: "object",
      properties: {
        path: { type: "string", description: "相对仓库根的文件路径" },
        start_line: { type: "integer", minimum: 1, description: "起始行，默认 1" },
        end_line: { type: "integer", minimum: 1, description: "结束行，默认文件末尾" },
        max_chars: { type: "integer", minimum: 1000, maximum: 40000, description: "最多返回字符数，默认 12000" },
      },
      required: ["path"],
      additionalProperties: false,
    },
  },
  {
    name: "list_docs",
    description:
      "列出知识库中的文本文件（路径相对仓库根），用于浏览目录结构。subdir 相对 docs/ 目录，省略则列出全部。",
    inputSchema: {
      type: "object",
      properties: {
        subdir: { type: "string", description: "可选，限定在 docs/ 下的子目录" },
      },
      additionalProperties: false,
    },
  },
];

const HANDLERS = {
  search_docs: toolSearchDocs,
  read_doc: toolReadDoc,
  list_docs: toolListDocs,
};

function reply(id, result) {
  send({ jsonrpc: "2.0", id, result });
}

function send(message) {
  try {
    process.stdout.write(`${JSON.stringify(message)}\n`);
  } catch {
    process.exit(0);
  }
}

function handleMessage(msg) {
  if (!msg || typeof msg !== "object") return;
  const { id, method, params } = msg;
  if (id === undefined || id === null) return; // 通知或客户端响应，不需要回包

  try {
    if (method === "initialize") {
      reply(id, {
        protocolVersion: typeof params?.protocolVersion === "string" ? params.protocolVersion : "2024-11-05",
        capabilities: { tools: {} },
        serverInfo: { name: SERVER_NAME, version: SERVER_VERSION },
        instructions:
          "本地文档知识库，只读。回答部署、运维、排障问题前，先用 search_docs 检索，再用 read_doc 读命中文件；引用时给出文件路径和行号。",
      });
      return;
    }
    if (method === "ping") {
      reply(id, {});
      return;
    }
    if (method === "tools/list") {
      reply(id, { tools: TOOLS });
      return;
    }
    if (method === "tools/call") {
      const name = params?.name;
      const handler = HANDLERS[name];
      if (!handler) {
        send({ jsonrpc: "2.0", id, error: { code: -32602, message: `未知工具：${name}` } });
        return;
      }
      try {
        const text = handler(params?.arguments || {});
        reply(id, { content: [{ type: "text", text }] });
      } catch (err) {
        reply(id, { content: [{ type: "text", text: `错误：${err.message || err}` }], isError: true });
      }
      return;
    }
    send({ jsonrpc: "2.0", id, error: { code: -32601, message: `未实现的方法：${method}` } });
  } catch (err) {
    send({ jsonrpc: "2.0", id, error: { code: -32603, message: String(err.message || err) } });
  }
}

const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on("line", (line) => {
  if (!line.trim()) return;
  let msg;
  try {
    msg = JSON.parse(line);
  } catch {
    return;
  }
  handleMessage(msg);
});
rl.on("close", () => process.exit(0));
process.stdout.on("error", () => process.exit(0));
