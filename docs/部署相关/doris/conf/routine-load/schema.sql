-- Routine Load 实验表（Doris 4.0.8，单机 1FE+1BE）
-- 会重建 rl_lab 库，实验环境使用

DROP DATABASE IF EXISTS rl_lab;
CREATE DATABASE rl_lab;

CREATE TABLE rl_lab.rl_json (
  id BIGINT NOT NULL,
  event_date DATE,
  event_time DATETIME,
  amount DECIMAL(12,2),
  status VARCHAR(32),
  payload VARCHAR(256)
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 3
PROPERTIES("replication_num" = "1");

CREATE TABLE rl_lab.rl_csv (
  id BIGINT NOT NULL,
  event_date DATE,
  event_time DATETIME,
  amount DECIMAL(12,2),
  status VARCHAR(32)
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 3
PROPERTIES("replication_num" = "1");

CREATE TABLE rl_lab.rl_schema (
  id BIGINT NOT NULL,
  event_date DATE,
  event_time DATETIME,
  amount DECIMAL(12,2),
  status VARCHAR(32)
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 3
PROPERTIES("replication_num" = "1");

CREATE TABLE rl_lab.rl_json_strict (
  id BIGINT NOT NULL,
  event_date DATE,
  event_time DATETIME,
  amount DECIMAL(12,2),
  status VARCHAR(32),
  payload VARCHAR(256)
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 3
PROPERTIES("replication_num" = "1");

CREATE TABLE rl_lab.rl_offset (
  id BIGINT NOT NULL,
  event_date DATE,
  event_time DATETIME,
  amount DECIMAL(12,2),
  status VARCHAR(32)
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 3
PROPERTIES("replication_num" = "1");

CREATE TABLE rl_lab.rl_fail (
  id BIGINT NOT NULL,
  event_date DATE,
  event_time DATETIME,
  amount DECIMAL(12,2),
  status VARCHAR(32)
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

-- 错误处理策略：5% 软错误 / 20% 硬错误 / 100% 全坏 / 绝对值阈值
CREATE TABLE rl_lab.rl_soft (
  id BIGINT NOT NULL,
  event_date DATE,
  event_time DATETIME,
  amount DECIMAL(12,2),
  status VARCHAR(32)
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

CREATE TABLE rl_lab.rl_hard (
  id BIGINT NOT NULL,
  event_date DATE,
  event_time DATETIME,
  amount DECIMAL(12,2),
  status VARCHAR(32)
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

CREATE TABLE rl_lab.rl_allbad (
  id BIGINT NOT NULL,
  event_date DATE,
  event_time DATETIME,
  amount DECIMAL(12,2),
  status VARCHAR(32)
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");

CREATE TABLE rl_lab.rl_abs (
  id BIGINT NOT NULL,
  event_date DATE,
  event_time DATETIME,
  amount DECIMAL(12,2),
  status VARCHAR(32)
) DUPLICATE KEY(id)
DISTRIBUTED BY HASH(id) BUCKETS 1
PROPERTIES("replication_num" = "1");
