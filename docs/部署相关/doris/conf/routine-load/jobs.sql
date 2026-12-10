-- Routine Load job（Doris 4.0.8）
-- 默认从 OFFSET_END 开始；要回溯历史用 kafka_offsets，见文件末尾
-- topic 需先在 Kafka 创建：rl-json / rl-csv / rl-schema / rl-strict / rl-offset / rl-fail

CREATE ROUTINE LOAD rl_lab.rl_json_job ON rl_json
PROPERTIES (
  "format" = "json",
  "jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\",\"$.payload\"]",
  "max_error_number" = "100",
  "strict_mode" = "false",
  "timezone" = "Asia/Shanghai",
  "desired_concurrent_number" = "1",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-json",
  "kafka_partitions" = "0,1,2"
);

-- CSV：column_separator 不是合法 job property，默认分隔符是 TAB
CREATE ROUTINE LOAD rl_lab.rl_csv_job ON rl_csv
COLUMNS(id, event_date, event_time, amount, status)
PROPERTIES (
  "format" = "csv",
  "max_error_number" = "100",
  "strict_mode" = "false",
  "timezone" = "Asia/Shanghai",
  "desired_concurrent_number" = "1",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-csv",
  "kafka_partitions" = "0,1,2"
);

CREATE ROUTINE LOAD rl_lab.rl_schema_job ON rl_schema
PROPERTIES (
  "format" = "json",
  "jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\"]",
  "max_error_number" = "100",
  "strict_mode" = "false",
  "timezone" = "Asia/Shanghai",
  "desired_concurrent_number" = "1",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-schema",
  "kafka_partitions" = "0,1,2"
);

CREATE ROUTINE LOAD rl_lab.rl_json_strict_job ON rl_json_strict
PROPERTIES (
  "format" = "json",
  "jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\",\"$.payload\"]",
  "max_error_number" = "1000",
  "max_filter_ratio" = "1.0",
  "strict_mode" = "true",
  "timezone" = "Asia/Shanghai",
  "desired_concurrent_number" = "1",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-strict",
  "kafka_partitions" = "0,1,2"
);

-- offset 实验二选一：先建 default 验证 0 行，STOP 后再建 begin；不要同时跑两个
-- 默认 OFFSET_END：job 创建前已经在 topic 里的消息不补
CREATE ROUTINE LOAD rl_lab.rl_offset_default ON rl_offset
PROPERTIES (
  "format" = "json",
  "jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\"]",
  "desired_concurrent_number" = "1",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-offset",
  "kafka_partitions" = "0,1,2"
);

-- 从每个分区最早位置开始：kafka_offsets 是“按分区顺序的逗号列表”
-- 不能写 0:0,1:0,2:0；kafka_default_start_offset / kafka_default_offsets 在 4.0.8 不生效
CREATE ROUTINE LOAD rl_lab.rl_offset_begin ON rl_offset
PROPERTIES (
  "format" = "json",
  "jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\"]",
  "desired_concurrent_number" = "1",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-offset",
  "kafka_partitions" = "0,1,2",
  "kafka_offsets" = "OFFSET_BEGINNING,OFFSET_BEGINNING,OFFSET_BEGINNING"
);

-- max_error_number=0 + strict：首条坏行即 PAUSED
CREATE ROUTINE LOAD rl_lab.rl_fail_job ON rl_fail
PROPERTIES (
  "format" = "json",
  "jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\"]",
  "max_error_number" = "0",
  "max_filter_ratio" = "0",
  "strict_mode" = "true",
  "timezone" = "Asia/Shanghai",
  "desired_concurrent_number" = "1",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-fail",
  "kafka_partitions" = "0"
);

-- ── 错误处理策略：继续跑 + 分级告警 ──
-- 5% 坏数据：低于 max_filter_ratio=0.1，job 应继续跑
CREATE ROUTINE LOAD rl_lab.rl_soft_job ON rl_soft
PROPERTIES (
  "format" = "json",
  "jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\"]",
  "strict_mode" = "true",
  "max_error_number" = "30000",
  "max_filter_ratio" = "0.1",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000",
  "desired_concurrent_number" = "1"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-soft",
  "kafka_partitions" = "0"
);

-- 20% 坏数据：超过 max_filter_ratio=0.1，job 应 PAUSED
CREATE ROUTINE LOAD rl_lab.rl_hard_job ON rl_hard
PROPERTIES (
  "format" = "json",
  "jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\"]",
  "strict_mode" = "true",
  "max_error_number" = "30000",
  "max_filter_ratio" = "0.1",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000",
  "desired_concurrent_number" = "1"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-hard",
  "kafka_partitions" = "0"
);

-- 100% 坏数据但 max_filter_ratio=1.0：job 仍 RUNNING，loadedRows=0，需要靠监控发现
CREATE ROUTINE LOAD rl_lab.rl_allbad_job ON rl_allbad
PROPERTIES (
  "format" = "json",
  "jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\"]",
  "strict_mode" = "true",
  "max_error_number" = "100000",
  "max_filter_ratio" = "1.0",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000",
  "desired_concurrent_number" = "1"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-allbad",
  "kafka_partitions" = "0"
);

-- 绝对错误行阈值：11 条坏行 > max_error_number=10，job 应 PAUSED
CREATE ROUTINE LOAD rl_lab.rl_abs_job ON rl_abs
PROPERTIES (
  "format" = "json",
  "jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\"]",
  "strict_mode" = "true",
  "max_error_number" = "10",
  "max_filter_ratio" = "1.0",
  "max_batch_interval" = "3",
  "max_batch_rows" = "300000",
  "desired_concurrent_number" = "1"
)
FROM KAFKA (
  "kafka_broker_list" = "10.10.12.141:9092",
  "kafka_topic" = "rl-abs",
  "kafka_partitions" = "0"
);
