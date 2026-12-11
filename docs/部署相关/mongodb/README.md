# MongoDB 部署与运维(mongodb)

> - **版本基线**:MongoDB 8.0 LTS(实测 8.0.40)。其他版本(5.0 / 6.0 / 7.0 / 8.2)一律不覆盖,不做版本差异表,不写跨大版本升级。
> - **实测环境**:PVE 虚机 8 台(4C/8G ×5、2C/4G ×3),Ubuntu 26.04 LTS,docker 29.1.3,2026-12-10。所有命令与输出均来自该环境实测,未经实测的内容会明确标注。慢日志巡检篇另在 161 的独立实验容器 `mongo-slow`(127.0.0.1:27019,MongoDB 8.0.40)上造 30 万文档实测。
> - **部署形态**:docker 单机 → 三节点副本集 → 分片集群(config server ×3 + shard ×2 + mongos ×2)。参数以 [conf/](conf/) 模板管理。

## 文章索引

| 编号 | 文章 | 内容 | 状态 |
| --- | --- | --- | --- |
| 1 | [安装部署-单机docker](1.安装部署-单机docker.md) | 目录规划、最小配置、启动参数、认证初始化与验证 | ✅ 已实测 |
| 2 | [参数基线与配置模板](2.参数基线与配置模板.md) | 决策参数表、conf/ 三层模板、漂移纪律 | ✅ 已实测 |
| 3 | [账号与安全](3.账号与安全.md) | SCRAM 认证、角色最小权限、keyfile 与 TLS | ✅ 已实测 |
| 4 | [备份与恢复](4.备份与恢复.md) | mongodump --oplog、恢复演练、oplog 点恢复 | ✅ 已实测 |
| 5 | [副本集集群](5.副本集集群.md) | 三节点组网、选举、写关注、故障切换、冷启动 | ✅ 已实测 |
| 6 | [分片集群与mongos](6.分片集群与mongos.md) | config server、shard、分片键、均衡与扩容 | ✅ 已实测 |
| 7 | [oplog与物理备份深入](7.oplog与物理备份深入.md) | oplog 结构、窗口估算、快照一致性、PBM | ✅ 已实测 |
| 8 | [日常运维与排障](8.日常运维与排障.md) | profiler、索引治理、compact、排障字典 | ✅ 已实测 |
| 9 | [监控与告警](9.监控与告警.md) | mongodb_exporter、PromQL、副本集与分片告警 | ✅ 已实测 |
| 10 | [性能参数实测与调优](10.性能参数实测与调优.md) | 写关注定价、并发曲线、参数裁决 | ✅ 已实测 |
| 11 | [Java MongoDB开发规范](11.Java MongoDB开发规范.md) | 驱动接入、数据模型、查询/索引、批量与事务、安全与可观测 | ✅ 已实测 |
| 12 | [慢日志巡检](12.慢日志巡检.md) | profiler/slowOp、system.profile 聚合、currentOp/killOp、索引前后对比、轮转与阈值 | ✅ 已实测 |

## 阅读路径

- **从零搭一套**:1 → 2 → 3 → 4(单机闭环)→ 5 → 6(进集群);
- **只管单机**:1 → 2 → 3 → 4 → 8;
- **接手在跑的库**:8 → 4 → 2(对照基线找漂移);
- **备份深入**:4 → 7(oplog、快照一致性、PBM);
- **只看性能调优**:2(基线与模板)→ 10(逐参数实测裁决);
- **Java 接入**:11(驱动、事务、索引与幂等);
- **分片专项**:5(先理解复制)→ 6(分片与 mongos);
- **慢日志巡检**:12(profiler/TopN/currentOp/索引复测)→ 8(索引与排障)→ 9(指标告警)。

## 组件介绍

> 2007 年 10gen 立项,2009 年开源;名字取自 humongous,把 JSON 文档直接存进数据库,用副本集和分片把关系库要手工拼的高可用与水平扩展做成了内置能力。

### 诞生背景

```mermaid
timeline
    title MongoDB 版本与归属里程碑
    2007 : 10gen 立项(Dwight Merriman / Eliot Horowitz / Kevin Ryan)
    2009 : 首次公开发布,名字取自 humongous
    2013 : 公司更名 MongoDB Inc.
    2017 : 纳斯达克 IPO
    2018 : 4.0 引入多文档事务,许可证改为 SSPL
    2021 : 5.0 原生时间序列集合
    2022 : 6.0 时间序列集合改进
    2024 : 8.0 LTS
```

10gen 最初想做的是平台即服务,数据库只是其中一块;做着做着发现"文档模型 + 自动分片"才是市场缺口,2009 年把数据库单独开源,名字从 "humongous"(海量)缩成 MongoDB。与 MySQL 的路线不同,它一上来就把**水平扩展**写进核心:数据按分片键切开,副本集负责每一片的可用性,应用侧通过 mongos 或驱动看成一个逻辑库。

2013 年公司更名 MongoDB Inc.,2017 年上市;2018 年的 4.0 补上多文档事务,把"文档库不能做事务"的旧印象抹掉,同年许可证从 AGPL 改为 SSPL——云厂商不能直接拿去做托管服务,社区版与商业版的边界从此按"是否对外提供托管"划。2024 年的 8.0 是当前 LTS,本文档集以它为基线。

选 8.0 LTS 的理由:长期支持窗口、副本集与分片能力成熟、`mongosh` 与 Database Tools 配套齐整、监控与备份生态(Percona 系)完整。

### 功能特色

| 功能 | 说明 | 语法/入口 |
| --- | --- | --- |
| 文档模型 | BSON 文档,字段可嵌套数组与子文档;单文档上限 16MB | `db.coll.insertOne({...})` |
| 副本集 | 自动选主、多数派写关注、自动故障切换 | `rs.initiate()` / `rs.status()` |
| 分片 | 按分片键水平切分,config server 存元数据,mongos 路由 | `sh.addShard()` / `sh.status()` |
| 多文档事务 | 4.0 起支持,快照隔离;跨分片事务 4.2 起 | `session.startTransaction()` |
| 索引体系 | 单键/复合/多键/文本/地理/TTL/部分索引;B-tree | `createIndex()` / `explain()` |
| 聚合管道 | `$match`/`$group`/`$lookup`/`$facet` 等阶段组合 | `db.coll.aggregate([...])` |
| Change Streams | 副本集/分片上的变更订阅,断点续传 | `db.coll.watch()` |
| 读写关注 | writeConcern(w/j)、readConcern、readPreference 三轴 | 连接串 / 写操作选项 |
| 认证 | SCRAM-SHA-256(默认)、x.509;内部 keyfile | `db.createUser()` / `security.keyFile` |
| 许可 | SSPL(社区版);托管服务需商业授权 | — |

### 使用速查

| 场景 | 命令 | 实测出处 |
| --- | --- | --- |
| 版本 | `db.version()` | 第 1 篇 |
| 认证身份 | `db.runCommand({connectionStatus:1})` | 第 1 篇 |
| 探活(免认证) | `db.adminCommand({ping:1})` | 第 1 篇 |
| 认证机制 | `db.adminCommand({getParameter:1,authenticationMechanisms:1})` | 第 1 篇 |
| 副本集状态 | `rs.status()` | 第 5 篇 |
| oplog 窗口 | `rs.printReplicationInfo()` | 第 5 / 7 篇 |
| 分片状态 | `sh.status()` | 第 6 篇 |
| 慢查询开关 | `db.setProfilingLevel(1,{slowms:100})` | 第 8 篇 |
| 执行计划 | `db.coll.find({...}).explain("executionStats")` | 第 8 篇 |
| 逻辑备份 | `mongodump --oplog --out /backup` | 第 4 篇 |

### 核心原理

#### 1. BSON 与文档模型:嵌入还是引用

```mermaid
flowchart LR
    APP["应用对象"] --> BSON["BSON 文档(键值 + 类型)"]
    BSON --> D1["嵌入:订单里直接放商品数组"]
    BSON --> D2["引用:订单只存 user_id"]
    D1 -->|"一次查询取全,写放大"| W1["读快、更新整文档"]
    D2 -->|"两次查询/聚合 $lookup"| W2["独立更新,避免大文档"]
```

MongoDB 存的是 BSON(二进制 JSON),除了 JSON 的字符串/数字/布尔/数组/对象,还多了 `ObjectId`、`Date`、`Decimal128`、二进制等类型。**单文档上限 16MB**,这条线决定建模:一对少量、读多写少、总是一起查的数据适合**嵌入**;一对海量、独立更新、需要分页的数据适合**引用**。文档模型没有强 schema,但可以加 `$jsonSchema` 校验;字段名会重复存进每个文档,长字段名在大集合上是实打实的空间成本。

原理落点:第 2 篇的 `cacheSizeGB` 要按热工作集估,第 8 篇的索引与慢查询治理都建立在"一次查询命中的文档形态"上。

#### 2. WiredTiger:checkpoint + journal 的双保险

```mermaid
flowchart TD
    W["写操作"] --> C["WiredTiger cache(脏页)"]
    C -->|"每 100ms 左右"| J["journal(WAL,顺序写)"]
    C -->|"每 60s"| CP["checkpoint(刷盘)"]
    J -->|"崩溃恢复:重放 checkpoint 之后的 journal"| C
    CP --> F["数据文件(.wt)"]
    R["读操作"] --> C
    C -->|"未命中"| F
```

WiredTiger 是 8.0 的默认存储引擎(3.2 起)。写先落到 cache 里的页并标记脏,后台按 checkpoint 周期(默认 60s)刷进数据文件;两次 checkpoint 之间的变更靠 journal(WAL)保命,崩溃后从最近 checkpoint 重放 journal,所以**已提交的数据不会因为掉电丢**。MVCC 用事务时间戳给页做多版本,读不阻塞写;压缩默认 snappy,可换 zstd 换 CPU。

cache 默认取 `(内存 - 1G) × 50%`,下限 256MB。这个值和 MySQL 的 buffer pool 一样是"最大一块内存",但它缓存的是**压缩后的页解压后的形态**,不能简单按数据量 1:1 估。第 2 篇给基线,第 10 篇用 YCSB 实测拐点。

#### 3. 索引:B-tree、复合前缀与 ESR

```mermaid
flowchart LR
    Q["查询条件 + 排序"] --> IX["复合索引 (a,b,c)"]
    IX -->|"等值 a、等值 b、范围 c"| SCAN["索引区间扫描"]
    SCAN -->|"需要其他字段"| FETCH["回表取文档"]
    SCAN -->|"所需字段全在索引"| COV["覆盖查询,免回表"]
```

索引是 B-tree,复合索引按字段顺序排列,**只能从最左前缀用起**:`(a,b,c)` 能服务 `a`、`a+b`、`a+b+c`,单独查 `b` 用不上。设计顺序按 **ESR**:等值(Equality)字段在前,排序(Sort)字段其次,范围(Range)字段最后。数组字段上的索引是 multikey,每个数组元素一条索引项;文本索引、地理索引、TTL 索引、部分索引各有独立语义。

`explain("executionStats")` 看 `totalKeysExamined` / `totalDocsExamined` / `nReturned`:三者接近说明索引选得准;`totalDocsExamined` 远大于 `nReturned` 就是回表太多。第 8 篇的索引治理按这套指标做。

#### 4. oplog 与副本集:多数派提交

```mermaid
sequenceDiagram
    autonumber
    participant C as 客户端
    participant P as PRIMARY
    participant O as local.oplog.rs
    participant S1 as SECONDARY-1
    participant S2 as SECONDARY-2

    C->>P: 写操作(w:majority)
    P->>P: 本地执行并写 oplog
    P->>S1: 拉取 oplog 并重放
    P->>S2: 拉取 oplog 并重放
    S1-->>P: 确认
    S2-->>P: 确认
    Note over P: 多数派(含自己)确认后才向客户端应答
    P-->>C: 写成功
```

副本集里每个成员都存一份**全量数据 + oplog**。oplog 是 `local` 库的 capped collection,记录的是**幂等的行级变更**(`$set`/`$unset`/删除),从库拉取后重放;`w:majority` 表示多数派成员确认后才应答,主库挂了已应答的写不会丢(和 MySQL 半同步/MGR 的 RPO 讨论同一件事,实现路径不同)。

主库失联后,剩余成员按 priority 与最新 oplog 选新主;旧主恢复回来若发现自己的 oplog 与新主分叉,会把分叉部分写进 rollback 文件再回滚。**回滚文件不是备份**,里面的操作要人工判断是否重放。第 5 篇用三台 VM 实测选主时间线与回滚边界,第 7 篇拆 oplog 结构与窗口估算。

#### 5. 分片:mongos 路由 + config server 元数据

```mermaid
flowchart LR
    APP["应用 / 驱动"] --> M1["mongos-1"]
    APP --> M2["mongos-2"]
    M1 --> CS["config server 副本集(元数据)"]
    M2 --> CS
    M1 --> SH1["shard-1(副本集)"]
    M1 --> SH2["shard-2(副本集)"]
    M2 --> SH1
    M2 --> SH2
    BAL["balancer"] -->|"迁移 chunk"| SH1
    BAL --> SH2
```

分片集群由三类角色组成:**config server** 存分片键范围、chunk 分布、集合元数据,必须是副本集;**shard** 存实际数据,每个 shard 自身也是副本集;**mongos** 是无状态路由,客户端连 mongos,按分片键把请求转发到目标 shard。数据按分片键切成 chunk(默认 128MB),balancer 在 shard 间迁移 chunk 做均衡。

分片键选定后只能 `refine`,不能随意更换,且唯一索引必须包含分片键;选错分片键(低基数、单调递增、热点集中)会让 chunk 迁移和查询路由都难受。第 6 篇用 config ×3 + shard ×2 + mongos ×2 实测部署顺序、均衡与扩容。

#### 6. 多文档事务与读写关注

```mermaid
sequenceDiagram
    autonumber
    participant A as 应用
    participant S as session
    participant P as PRIMARY

    A->>S: startTransaction()
    S->>P: 事务内第一条写(获取快照)
    A->>S: 多条文档读写
    A->>S: commitTransaction()
    S->>P: 提交(writeConcern 生效)
    P-->>S: 多数派确认
    S-->>A: 提交成功
    Note over P: 事务内读快照隔离,冲突时 Abort/重试
```

4.0 起支持多文档事务,4.2 起支持跨分片事务。事务提供**快照隔离**:事务内看到的是事务开始时的快照,写冲突由 WiredTiger 检测,冲突方收到 `WriteConflict` 需要重试。事务有生命周期上限(`transactionLifetimeLimitSeconds`,默认 60s),长事务会拖住 oplog 截断与 cache 回收。

读写关注是三个独立旋钮:`writeConcern`(w/j)管"写多可靠",`readConcern`(local/majority/snapshot)管"读多新",`readPreference`(primary/secondary/nearest)管"从哪读"。第 3 篇讲认证与权限,第 5 篇讲副本集下的写关注代价,第 10 篇用 YCSB 实测 `w:majority` 与 `j:true` 的延迟定价。

### 与本文档集的衔接

| 原理点 | 实测印证 | 文章 |
| --- | --- | --- |
| 认证机制与初始 root | `getParameter` 返回 SCRAM-SHA-1/256;initdb 只在空目录生效 | [第 1 篇 安装部署-单机docker](1.安装部署-单机docker.md) |
| 文档模型与索引 | 复合索引、回表、覆盖查询、ESR | [第 8 篇](8.日常运维与排障.md) |
| WiredTiger 与写关注 | journal、`w:majority`、`j:true` 的延迟定价(cache 曲线因数据集太小未做) | [第 2 篇](2.参数基线与配置模板.md) / [第 10 篇](10.性能参数实测与调优.md) |
| oplog 与多数派 | 选主时间线、回滚文件、oplog 窗口 | [第 5 篇](5.副本集集群.md) / [第 7 篇](7.oplog与物理备份深入.md) |
| 分片与 chunk 迁移 | addShard、balancer、chunk 切分与迁移 | [第 6 篇](6.分片集群与mongos.md) |
| 多文档事务与写关注 | `w:majority` / `j:true` 延迟对比 | [第 10 篇](10.性能参数实测与调优.md) |
| Java 驱动接入与事务 | MongoClient 设置、bulkWrite、withTransaction、11000 处理 | [第 11 篇](11.Java MongoDB开发规范.md) |

读法建议:先读本节建立模型,再进编号文章看实测;排障时先回本节找机制,再查第 8 篇的排障字典。

## 资料索引(官方与工具文档)

原则:链接为主、摘录为辅、整本离线包不进仓库。需要引用官方内容时摘录进正文,注明"摘自 8.0 手册 ×节"+链接;隔离网段需要离线手册时,自行下载归档到对象存储,这里只记入口。

- MongoDB 8.0 手册:https://www.mongodb.com/docs/manual/
- mongosh:https://www.mongodb.com/docs/mongodb-shell/
- Database Tools(mongodump/mongorestore/mongoexport):https://www.mongodb.com/docs/database-tools/
- Percona Backup for MongoDB:https://docs.percona.com/percona-backup-mongodb/
- mongodb_exporter:https://github.com/percona/mongodb_exporter
- YCSB:https://github.com/brianfrankcooper/YCSB

## 关联

- **巡检**:`docs/skills/巡检/inspect-middleware/references/` 目前没有 `mongo.md`,第 9 篇的巡检项编号暂时自建,后续补巡检 reference 时再对齐;
- **监控**:第 9 篇以 serverStatus / replSetGetStatus / collStats 指标面为主,与巡检的命令面互补;
- 服务器层面(CPU/内存/磁盘/容器运行时)的巡检归 [inspect-server](../../skills/巡检/inspect-server/SKILL.md) 域。

## 新增与修改

1. 命令、参数、输出先在实验机(mongo-1/2/3、mongo-cfg1/2/3、mongo-shard1/2,PVE 161–168)实测,再入文;文档正文标注实测版本与日期;
2. 参数基线的唯一真源是 [conf/](conf/) 模板与第 2 篇的决策参数表,巡检脚本、监控告警引用它们,不自行发明;
3. 新增文章 = 本文件索引表加行 + 按统一骨架写(版本与环境写进正文 → 适用场景 → 正文 → 已知坑 → 互链)。
