-- Routine Load 实验查询（Doris 4.0.8）
USE rl_lab;

-- job 列表 / 状态
SHOW ROUTINE LOAD;
SHOW ROUTINE LOAD FOR rl_json_job\G
SHOW ROUTINE LOAD FOR rl_json_strict_job\G
SHOW ROUTINE LOAD FOR rl_csv_job\G
SHOW ROUTINE LOAD FOR rl_schema_job\G
SHOW ROUTINE LOAD FOR rl_offset_default\G
SHOW ROUTINE LOAD FOR rl_offset_begin\G
SHOW ROUTINE LOAD FOR rl_fail_job\G

-- 日期格式结果：非 strict，非法值落 NULL 且 errorRows 仍为 0
SELECT id, event_date, event_time, amount, payload
FROM rl_json ORDER BY id;

-- strict：非法值计入 errorRows，ErrorLogUrls 可查逐行原因
SELECT id, event_date, event_time, amount, payload
FROM rl_json_strict ORDER BY id;

-- CSV：默认 TAB 分隔，第 11 行字段换序后 event_date 静默变 NULL
SELECT id, event_date, event_time, amount, status
FROM rl_csv ORDER BY id;

-- 字段变更
SELECT id, event_date, event_time, amount, extra, required_default
FROM rl_schema ORDER BY id;

-- offset：default job 0 行；begin job 3 行
SELECT COUNT(*) AS offset_rows FROM rl_offset;
SELECT * FROM rl_offset ORDER BY id;

-- 失败 job
SELECT * FROM rl_fail ORDER BY id;

-- 错误日志 URL 从 SHOW ROUTINE LOAD 的 ErrorLogUrls 取，用 curl 打开：
-- curl -s "<ErrorLogUrls>"

-- 错误策略 job
SHOW ROUTINE LOAD FOR rl_soft_job\G
SHOW ROUTINE LOAD FOR rl_hard_job\G
SHOW ROUTINE LOAD FOR rl_allbad_job\G
SHOW ROUTINE LOAD FOR rl_abs_job\G

-- 监控脚本（在 shell 里执行）：
-- DORIS_DB=rl_lab python3 monitor.py
