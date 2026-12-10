-- Routine Load 字段变更实验（按顺序手工执行，观察每步 State/Statistic）
USE rl_lab;

-- 1. 运行中加列：job 不会自动 PAUSE，新 JSON 字段也不会自动映射
ALTER TABLE rl_schema ADD COLUMN extra VARCHAR(64) NULL;
SHOW ROUTINE LOAD FOR rl_schema_job\G

-- 2. ALTER ROUTINE LOAD 只支持 PAUSED 状态
-- 先直接改会报：Only supports modification of PAUSED jobs
ALTER ROUTINE LOAD FOR rl_schema_job
PROPERTIES ("jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\",\"$.extra\"]");

-- 3. 正确顺序：PAUSE -> ALTER -> RESUME
PAUSE ROUTINE LOAD FOR rl_schema_job;
ALTER ROUTINE LOAD FOR rl_schema_job
PROPERTIES ("jsonpaths" = "[\"$.id\",\"$.event_date\",\"$.event_time\",\"$.amount\",\"$.status\",\"$.extra\"]");
RESUME ROUTINE LOAD FOR rl_schema_job;
SHOW ROUTINE LOAD FOR rl_schema_job\G

-- 4. 运行中删除被 jsonpaths 引用的列：job 仍是 RUNNING，
--    但列顺序左移，后续 status 会静默写进 extra
ALTER TABLE rl_schema DROP COLUMN status;
SHOW ROUTINE LOAD FOR rl_schema_job\G

-- 5. NOT NULL 无默认值：存量表直接失败
-- Field 'required_col' doesn't have a default value
ALTER TABLE rl_schema ADD COLUMN required_col VARCHAR(32) NOT NULL;

-- 6. NOT NULL + DEFAULT 可以加，存量行回填默认值
ALTER TABLE rl_schema ADD COLUMN required_default VARCHAR(32) NOT NULL DEFAULT "x";
SELECT id, extra, required_default FROM rl_schema ORDER BY id;
