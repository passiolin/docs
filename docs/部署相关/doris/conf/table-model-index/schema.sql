-- Doris 4.0.8 表模型 / 索引实验建表脚本
-- 环境：单机 1 FE + 1 BE，replication_num=1，BUCKETS 8
-- 数据：orders 500 万行；docs_en 100 万行；docs_cn 50 万行

DROP DATABASE IF EXISTS demo;
CREATE DATABASE demo;

-- ── 订单主表：DUPLICATE 明细，order_id 单调递增 ──
CREATE TABLE demo.t_dup (
  order_id BIGINT NOT NULL,
  user_id INT,
  city VARCHAR(32),
  category VARCHAR(32),
  product VARCHAR(64),
  description VARCHAR(512),
  amount DECIMAL(12,2),
  ts DATETIME,
  is_paid TINYINT
) DUPLICATE KEY(order_id)
DISTRIBUTED BY HASH(order_id) BUCKETS 8
PROPERTIES("replication_num" = "1");

-- 无额外索引的对照表
CREATE TABLE demo.t_idx_base LIKE demo.t_dup;

-- Bloom Filter：高基数列等值
CREATE TABLE demo.t_idx_bloom (
  order_id BIGINT NOT NULL,
  user_id INT,
  city VARCHAR(32),
  category VARCHAR(32),
  product VARCHAR(64),
  description VARCHAR(512),
  amount DECIMAL(12,2),
  ts DATETIME,
  is_paid TINYINT
) DUPLICATE KEY(order_id)
DISTRIBUTED BY HASH(order_id) BUCKETS 8
PROPERTIES("replication_num" = "1",
           "bloom_filter_columns" = "user_id,product",
           "bloom_filter_fpp" = "0.05");

-- NGram Bloom Filter：LIKE '%x%'
CREATE TABLE demo.t_idx_ngram (
  order_id BIGINT NOT NULL,
  user_id INT,
  city VARCHAR(32),
  category VARCHAR(32),
  product VARCHAR(64),
  description VARCHAR(512),
  amount DECIMAL(12,2),
  ts DATETIME,
  is_paid TINYINT,
  INDEX idx_desc (description) USING NGRAM_BF PROPERTIES("gram_size"="3", "bf_size"="1024")
) DUPLICATE KEY(order_id)
DISTRIBUTED BY HASH(order_id) BUCKETS 8
PROPERTIES("replication_num" = "1");

-- 前缀索引：首个 Key 为 VARCHAR，用于验证 36 字节截断
CREATE TABLE demo.t_prefix_varchar (
  name VARCHAR(32) NOT NULL,
  id BIGINT NOT NULL,
  v INT
) DUPLICATE KEY(name, id)
DISTRIBUTED BY HASH(name) BUCKETS 1
PROPERTIES("replication_num" = "1");

-- ── AGGREGATE：city + dt + category 预聚合 ──
CREATE TABLE demo.t_agg (
  city VARCHAR(32),
  dt DATE,
  category VARCHAR(32),
  amount DECIMAL(12,2) SUM,
  max_amount DECIMAL(12,2) MAX,
  last_product VARCHAR(64) REPLACE,
  cnt BIGINT SUM
) AGGREGATE KEY(city, dt, category)
DISTRIBUTED BY HASH(city) BUCKETS 8
PROPERTIES("replication_num" = "1");

-- 小表：精确验证 SUM/MAX/REPLACE/REPLACE_IF_NOT_NULL
CREATE TABLE demo.t_agg_sem (
  k INT,
  v INT SUM,
  m INT MAX,
  r VARCHAR(32) REPLACE,
  rn VARCHAR(32) REPLACE_IF_NOT_NULL
) AGGREGATE KEY(k)
DISTRIBUTED BY HASH(k) BUCKETS 1
PROPERTIES("replication_num" = "1");

-- 小表：精确验证 DUPLICATE 保留重复 Key
CREATE TABLE demo.t_dup_sem (
  k INT,
  v INT
) DUPLICATE KEY(k)
DISTRIBUTED BY HASH(k) BUCKETS 1
PROPERTIES("replication_num" = "1");

-- ── UNIQUE：MoW / MoR / sequence / row store ──
CREATE TABLE demo.t_uniq_mow (
  order_id BIGINT NOT NULL,
  user_id INT,
  city VARCHAR(32),
  category VARCHAR(32),
  product VARCHAR(64),
  description VARCHAR(512),
  amount DECIMAL(12,2),
  ts DATETIME,
  is_paid TINYINT
) UNIQUE KEY(order_id)
DISTRIBUTED BY HASH(order_id) BUCKETS 8
PROPERTIES("replication_num" = "1",
           "enable_unique_key_merge_on_write" = "true");

CREATE TABLE demo.t_uniq_mor (
  order_id BIGINT NOT NULL,
  user_id INT,
  city VARCHAR(32),
  category VARCHAR(32),
  product VARCHAR(64),
  description VARCHAR(512),
  amount DECIMAL(12,2),
  ts DATETIME,
  is_paid TINYINT
) UNIQUE KEY(order_id)
DISTRIBUTED BY HASH(order_id) BUCKETS 8
PROPERTIES("replication_num" = "1",
           "enable_unique_key_merge_on_write" = "false");

CREATE TABLE demo.t_uniq_seq (
  order_id BIGINT NOT NULL,
  user_id INT,
  city VARCHAR(32),
  category VARCHAR(32),
  product VARCHAR(64),
  description VARCHAR(512),
  amount DECIMAL(12,2),
  ts DATETIME,
  is_paid TINYINT,
  ver BIGINT
) UNIQUE KEY(order_id)
DISTRIBUTED BY HASH(order_id) BUCKETS 8
PROPERTIES("replication_num" = "1",
           "function_column.sequence_col" = "ver");

CREATE TABLE demo.t_uniq_row (
  order_id BIGINT NOT NULL,
  user_id INT,
  city VARCHAR(32),
  category VARCHAR(32),
  product VARCHAR(64),
  description VARCHAR(512),
  amount DECIMAL(12,2),
  ts DATETIME,
  is_paid TINYINT
) UNIQUE KEY(order_id)
DISTRIBUTED BY HASH(order_id) BUCKETS 8
PROPERTIES("replication_num" = "1",
           "enable_unique_key_merge_on_write" = "true",
           "store_row_column" = "true");

-- ── 倒排索引：英文 100 万文档 ──
CREATE TABLE demo.t_inv_en (
  doc_id BIGINT NOT NULL,
  title VARCHAR(512),
  body VARCHAR(2048),
  category VARCHAR(32),
  amount DECIMAL(12,2),
  ts DATETIME,
  INDEX idx_title (title) USING INVERTED
    PROPERTIES("parser" = "english", "support_phrase" = "true"),
  INDEX idx_body (body) USING INVERTED
    PROPERTIES("parser" = "english", "support_phrase" = "true"),
  INDEX idx_category (category) USING INVERTED,
  INDEX idx_amount (amount) USING INVERTED,
  INDEX idx_ts (ts) USING INVERTED
) DUPLICATE KEY(doc_id)
DISTRIBUTED BY HASH(doc_id) BUCKETS 8
PROPERTIES("replication_num" = "1");

-- 中文 50 万文档：fine / coarse 两张
CREATE TABLE demo.t_inv_cn (
  doc_id BIGINT NOT NULL,
  title VARCHAR(512),
  body VARCHAR(2048),
  INDEX idx_title (title) USING INVERTED
    PROPERTIES("parser" = "chinese", "parser_mode" = "fine_grained", "support_phrase" = "true"),
  INDEX idx_body (body) USING INVERTED
    PROPERTIES("parser" = "chinese", "parser_mode" = "fine_grained", "support_phrase" = "true")
) DUPLICATE KEY(doc_id)
DISTRIBUTED BY HASH(doc_id) BUCKETS 8
PROPERTIES("replication_num" = "1");

CREATE TABLE demo.t_inv_cn_coarse (
  doc_id BIGINT NOT NULL,
  title VARCHAR(512),
  body VARCHAR(2048),
  INDEX idx_title (title) USING INVERTED
    PROPERTIES("parser" = "chinese", "parser_mode" = "coarse_grained", "support_phrase" = "true"),
  INDEX idx_body (body) USING INVERTED
    PROPERTIES("parser" = "chinese", "parser_mode" = "coarse_grained", "support_phrase" = "true")
) DUPLICATE KEY(doc_id)
DISTRIBUTED BY HASH(doc_id) BUCKETS 8
PROPERTIES("replication_num" = "1");

-- 存量建索引对照：先无索引，后 CREATE INDEX + BUILD INDEX
CREATE TABLE demo.t_inv_build (
  doc_id BIGINT NOT NULL,
  title VARCHAR(512),
  body VARCHAR(2048),
  category VARCHAR(32),
  amount DECIMAL(12,2),
  ts DATETIME
) DUPLICATE KEY(doc_id)
DISTRIBUTED BY HASH(doc_id) BUCKETS 8
PROPERTIES("replication_num" = "1");

-- support_phrase=false：同文档、同索引数，用于量化 phrase 存储代价
CREATE TABLE demo.t_inv_nophrase_big (
  doc_id BIGINT NOT NULL,
  title VARCHAR(512),
  body VARCHAR(2048),
  category VARCHAR(32),
  amount DECIMAL(12,2),
  ts DATETIME,
  INDEX idx_title (title) USING INVERTED
    PROPERTIES("parser" = "english", "support_phrase" = "false"),
  INDEX idx_body (body) USING INVERTED
    PROPERTIES("parser" = "english", "support_phrase" = "false")
) DUPLICATE KEY(doc_id)
DISTRIBUTED BY HASH(doc_id) BUCKETS 8
PROPERTIES("replication_num" = "1");

-- 显式 V3；4.0.8 的 SHOW CREATE TABLE 默认已是 V3
CREATE TABLE demo.t_inv_v3 (
  doc_id BIGINT NOT NULL,
  title VARCHAR(512),
  body VARCHAR(2048),
  category VARCHAR(32),
  amount DECIMAL(12,2),
  ts DATETIME,
  INDEX idx_title (title) USING INVERTED
    PROPERTIES("parser" = "english", "support_phrase" = "true"),
  INDEX idx_body (body) USING INVERTED
    PROPERTIES("parser" = "english", "support_phrase" = "true")
) DUPLICATE KEY(doc_id)
DISTRIBUTED BY HASH(doc_id) BUCKETS 8
PROPERTIES("replication_num" = "1",
           "inverted_index_storage_format" = "V3");

-- 小表：LIKE vs MATCH、大小写、ignore_above、phrase 未开启
CREATE TABLE demo.t_inv_like_sem (
  id BIGINT NOT NULL,
  title VARCHAR(100),
  INDEX idx_title (title) USING INVERTED PROPERTIES("parser" = "english")
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

CREATE TABLE demo.t_inv_case_sem (
  id BIGINT NOT NULL,
  t_lower VARCHAR(100),
  t_keep VARCHAR(100),
  INDEX idx_lower (t_lower) USING INVERTED
    PROPERTIES("parser" = "english", "lower_case" = "true"),
  INDEX idx_keep (t_keep) USING INVERTED
    PROPERTIES("parser" = "english", "lower_case" = "false")
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

CREATE TABLE demo.t_inv_ignore_sem (
  id BIGINT NOT NULL,
  s VARCHAR(1024),
  INDEX idx_s (s) USING INVERTED
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

CREATE TABLE demo.t_inv_nophrase_sem (
  id BIGINT NOT NULL,
  title VARCHAR(200),
  INDEX idx_title (title) USING INVERTED
    PROPERTIES("parser" = "english", "support_phrase" = "false")
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

-- 小表：phrase slop 语义
CREATE TABLE demo.t_inv_slop_sem (
  id BIGINT NOT NULL,
  title VARCHAR(200),
  INDEX idx_title (title) USING INVERTED
    PROPERTIES("parser" = "english", "support_phrase" = "true")
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

-- 小表：默认 stopwords vs stopwords=none
CREATE TABLE demo.t_inv_stop_sem (
  id BIGINT NOT NULL,
  s_default VARCHAR(100),
  s_none VARCHAR(100),
  INDEX idx_default (s_default) USING INVERTED PROPERTIES("parser" = "english"),
  INDEX idx_none (s_none) USING INVERTED
    PROPERTIES("parser" = "english", "stopwords" = "none")
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

-- 小表：UNIQUE MoW 更新/删除后的倒排索引维护
CREATE TABLE demo.t_uniq_inv_sem (
  id BIGINT NOT NULL,
  body VARCHAR(200),
  INDEX idx_body (body) USING INVERTED PROPERTIES("parser" = "english")
) UNIQUE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1",
           "enable_unique_key_merge_on_write" = "true");

-- 小表：FLOAT 倒排索引可建，但等值受浮点精度影响
CREATE TABLE demo.t_bad_float (
  id BIGINT NOT NULL,
  f FLOAT,
  INDEX idx_f (f) USING INVERTED
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

-- 小表：MoR 值列可建非分词倒排；分词倒排见第 9 篇报错
CREATE TABLE demo.t_bad_mor (
  k INT,
  v VARCHAR(100),
  INDEX idx_v (v) USING INVERTED
) UNIQUE KEY(k)
DISTRIBUTED BY HASH(k) BUCKETS 1
PROPERTIES("replication_num" = "1",
           "enable_unique_key_merge_on_write" = "false");
