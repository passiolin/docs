-- Doris 4.0.8 表模型 / 索引实验查询
-- 在 mysql -h127.0.0.1 -P9030 -uroot 下执行
-- 注意：UPDATE / DELETE / INSERT 会改实验数据，按小节分段执行

USE demo;

-- ════════ 第 6 篇：表模型 ════════

-- 6.1 DUPLICATE 保留重复 Key
SELECT * FROM t_dup_sem ORDER BY v;
SELECT COUNT(*) AS rows_all, COUNT(DISTINCT order_id) AS keys_all FROM t_dup;

-- 6.2 AGGREGATE 预聚合
SELECT k, v, m, r, rn FROM t_agg_sem ORDER BY k;
SELECT COUNT(*) AS agg_rows, SUM(cnt) AS raw_rows FROM t_agg;
SELECT * FROM t_agg ORDER BY city, dt, category LIMIT 5;

-- 6.3 UNIQUE MoW 更新 / 删除
SELECT COUNT(*) FROM t_uniq_mow;
SELECT order_id, amount, description FROM t_uniq_mow WHERE order_id = 1;
UPDATE t_uniq_mow SET amount = 8888.88 WHERE order_id = 3;
DELETE FROM t_uniq_mow WHERE order_id = 4999999;

-- 6.4 MoR：同一批整行更新后的计划与查询
EXPLAIN SELECT * FROM t_uniq_mow WHERE order_id = 123456;
EXPLAIN SELECT * FROM t_uniq_mor WHERE order_id = 123456;
SELECT order_id, amount FROM t_uniq_mor WHERE order_id = 1;

-- 6.5 sequence column：ver=2 应覆盖 ver=0
SELECT order_id, amount, ver FROM t_uniq_seq WHERE order_id IN (1, 2) ORDER BY order_id;

-- 6.6 部分列更新：只传 order_id + amount，其他列应保持原值
-- curl --location-trusted -u root: -H "column_separator:|" \
--   -H "partial_columns:true" -H "columns:order_id,amount" \
--   -T small/uniq_update.csv \
--   http://127.0.0.1:8030/api/demo/t_uniq_mow/_stream_load

-- 6.7 UPDATE / DELETE 边界
UPDATE t_dup SET amount = 0 WHERE order_id = 1;       -- Only unique table could be updated.
UPDATE t_agg SET amount = 0 WHERE city = 'city_00';   -- Only unique table could be updated.
DELETE FROM t_dup WHERE order_id = 1;                 -- 4.0.8 可执行
DELETE FROM t_agg WHERE city = 'city_00';             -- 4.0.8 可执行


-- ════════ 第 7 篇：普通索引 ════════

-- 7.1 前缀索引：首个 Key / 第二 Key
SELECT COUNT(*) FROM t_idx_base WHERE order_id = 2500000;
SELECT COUNT(*) FROM t_idx_base WHERE order_id BETWEEN 2500000 AND 2500009;
SELECT COUNT(*) FROM t_idx_base WHERE user_id = 12345;
SELECT COUNT(*) FROM t_prefix_varchar WHERE name = 'n0500';
SELECT COUNT(*) FROM t_prefix_varchar WHERE id = 500;

-- 7.2 Zone map：amount 与 order_id 相关，user_id 随机
SELECT SUM(amount) FROM t_idx_base WHERE amount BETWEEN 505 AND 510;
SELECT SUM(amount) FROM t_idx_base WHERE user_id BETWEEN 50000 AND 50010;

-- 7.3 Bloom filter：user_id 高基数，product 低基数
SELECT SUM(amount) FROM t_idx_base  WHERE user_id = 12345;
SELECT SUM(amount) FROM t_idx_bloom WHERE user_id = 12345;
SELECT SUM(amount) FROM t_idx_base  WHERE product = 'product_0123';
SELECT SUM(amount) FROM t_idx_bloom WHERE product = 'product_0123';

-- 7.4 NGram BF：rareterm 只在首批 10 万行，commonterm 全量
SET enable_function_pushdown = true;
SELECT SUM(amount) FROM t_idx_base  WHERE description LIKE '%rareterm%';
SELECT SUM(amount) FROM t_idx_ngram WHERE description LIKE '%rareterm%';
SET enable_function_pushdown = false;
SELECT SUM(amount) FROM t_idx_ngram WHERE description LIKE '%rareterm%';

-- 7.5 Bitmap index 在 4.0.8 不可用（报错留档）
-- CREATE INDEX idx_city ON t_idx_base(city) USING BITMAP;
-- mismatched input 'BITMAP' expecting {'INVERTED', 'NGRAM_BF', 'ANN'}

-- 7.6 索引开销
SHOW DATA;
SHOW CREATE TABLE t_idx_bloom;
SHOW CREATE TABLE t_idx_ngram;
SHOW INDEX FROM t_idx_ngram;


-- ════════ 第 8 篇：倒排索引查询 ════════

-- 8.1 基本 MATCH
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_ANY 'doris';            -- 1000000
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_ANY 'zephyr';           -- 1000
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_ANY 'quasar';           -- 500
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_ALL 'doris inverted';   -- 500000
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_ALL 'doris index';      -- 401000
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_PHRASE 'doris inverted index';      -- 100000
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_PHRASE 'index inverted doris';      -- 1000
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_PHRASE_PREFIX 'doris inv';          -- 499000
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_REGEXP 'doris.*';                   -- 1000000
SELECT COUNT(*) FROM t_inv_en WHERE multi_match(title, body, 'any', 'zephyr');      -- 1000
SELECT COUNT(*) FROM t_inv_en WHERE body MATCH_ANY 'rarebody';                      -- 10000

-- 8.2 phrase slop：exact / ~1 / ~2 / ~3 / ~3+
SELECT COUNT(*) FROM t_inv_slop_sem WHERE title MATCH_PHRASE 'doris inverted index';       -- 2
SELECT COUNT(*) FROM t_inv_slop_sem WHERE title MATCH_PHRASE 'doris inverted index ~1';    -- 4
SELECT COUNT(*) FROM t_inv_slop_sem WHERE title MATCH_PHRASE 'doris inverted index ~2';    -- 5
SELECT COUNT(*) FROM t_inv_slop_sem WHERE title MATCH_PHRASE 'doris inverted index ~3';    -- 5
SELECT COUNT(*) FROM t_inv_slop_sem WHERE title MATCH_PHRASE 'doris inverted index ~3+';   -- 4

-- 8.3 数值 / 日期 / IN
SELECT COUNT(*) FROM t_inv_en WHERE amount BETWEEN 100 AND 200;          -- 100025
SELECT COUNT(*) FROM t_inv_en WHERE ts > '2026-01-01 00:00:00';          -- 1000000
SELECT COUNT(*) FROM t_inv_en WHERE category IN ('cat_1', 'cat_2');      -- 200000

-- 8.4 确认走索引
SHOW INDEX FROM t_inv_en;
EXPLAIN SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_ANY 'zephyr';
-- PREDICATES: title MATCH_ANY 'zephyr'
-- pushAggOp=COUNT_ON_INDEX
SHOW QUERY PROFILE;   -- 4.0.8 只列最近 10 条；详情走 REST，见 profile_query.py
-- GET /rest/v1/query_profile
-- GET /rest/v1/query_profile/<profile_id>


-- ════════ 第 9 篇：坑与写放大 ════════

-- 9.1 LIKE vs MATCH
SELECT COUNT(*) FROM t_inv_like_sem WHERE title MATCH_ANY 'doris';   -- 900
SELECT COUNT(*) FROM t_inv_like_sem WHERE title LIKE '%doris%';      -- 1000
SELECT COUNT(*) FROM t_inv_en WHERE title LIKE '%doris%';            -- 1000000

-- 9.2 中文分词（以下计数按 50 万主语料；load.sh 末尾的 cn_seg.csv 会追加 5 条）
SELECT COUNT(*) FROM t_inv_cn WHERE title MATCH_ANY '数据库';        -- 500000
SELECT COUNT(*) FROM t_inv_cn WHERE title MATCH_ANY '倒排索引';      -- 250000
SELECT COUNT(*) FROM t_inv_cn WHERE title MATCH_ANY '性能优化';      -- 350000
SELECT COUNT(*) FROM t_inv_cn WHERE title MATCH_PHRASE '数据库 倒排索引'; -- 200000
SELECT COUNT(*) FROM t_inv_cn WHERE title MATCH_ANY '库';            -- 0
SELECT COUNT(*) FROM t_inv_cn WHERE title MATCH_ANY '南京';          -- fine=1
SELECT COUNT(*) FROM t_inv_cn_coarse WHERE title MATCH_ANY '南京';   -- coarse=0

-- 9.3 大小写 / ignore_above / stopwords
SELECT COUNT(*) FROM t_inv_case_sem WHERE t_lower MATCH_ANY 'doris'; -- 200
SELECT COUNT(*) FROM t_inv_case_sem WHERE t_keep  MATCH_ANY 'doris'; -- 100
SELECT COUNT(*) FROM t_inv_ignore_sem WHERE s = 'hello';             -- ScanRows=1
SELECT COUNT(*) FROM t_inv_ignore_sem WHERE s = REPEAT('x', 300);    -- ScanRows=3
-- CREATE TABLE ... PROPERTIES("stopwords" = "the,is")
-- Invalid inverted index 'stopWords' value: the,is, stopWords must be none

-- 9.4 类型 / 模型边界
SELECT id, f, f = 2.2 AS eq_22, f BETWEEN 2.2 AND 2.3 AS between_v
FROM t_bad_float ORDER BY id;                                        -- eq_22=0, between=1
-- AGGREGATE 值列建倒排：
-- index should only be used in columns of DUP_KEYS/UNIQUE_KEYS table
-- or key columns of AGG_KEYS table. invalid index: idx_v
-- MoR 值列建分词倒排：
-- INVERTED index with parser can NOT be used in value columns of
-- UNIQUE_KEYS table with merge_on_write disable. invalid index: idx_desc

-- 9.5 存量建索引：CREATE INDEX 只定义，BUILD INDEX 才建历史数据
SELECT COUNT(*) FROM t_inv_build WHERE title MATCH_ANY 'zephyr';       -- 全扫 1M 行
CREATE INDEX idx_title ON t_inv_build(title) USING INVERTED
  PROPERTIES("parser" = "english", "support_phrase" = "true");
SHOW INDEX FROM t_inv_build;
SHOW BUILD INDEX;                                                     -- 需先 USE demo
BUILD INDEX idx_title ON t_inv_build;
SHOW BUILD INDEX;                                                     -- WAITING_TXN -> USING -> FINISHED
SELECT COUNT(*) FROM t_inv_build WHERE title MATCH_ANY 'zephyr';      -- 1000
DROP INDEX idx_title ON t_inv_build;

-- 9.6 开关与扩展上限
SET enable_inverted_index_query = false;
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_ANY 'zephyr';         -- 全扫 1M 行
SET enable_inverted_index_query = true;
SET inverted_index_max_expansions = 1;
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_PHRASE_PREFIX 'doris i';  -- 550000
SET inverted_index_max_expansions = 50;
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_PHRASE_PREFIX 'doris i';  -- 799000

-- 9.7 OR / NOT / NULL
SELECT COUNT(*) FROM t_inv_en WHERE title MATCH_ANY 'zephyr'
  OR body MATCH_ANY 'rarebody';                                       -- 11000
SELECT COUNT(*) FROM t_inv_en WHERE NOT (title MATCH_ANY 'zephyr');   -- 999000
-- INSERT INTO t_inv_en VALUES
--   (1000001, NULL, NULL, 'cat_0', 1.00, '2026-01-01 00:00:00');
SELECT COUNT(*) FROM t_inv_en WHERE title IS NULL;                    -- 1

-- 9.8 UNIQUE MoW 更新 / 删除后的索引维护
SELECT COUNT(*) FROM t_uniq_inv_sem WHERE body MATCH_ANY 'doris';     -- 2
UPDATE t_uniq_inv_sem SET body = 'zephyr newterm' WHERE id = 1;
SELECT COUNT(*) FROM t_uniq_inv_sem WHERE body MATCH_ANY 'doris';     -- 1
SELECT COUNT(*) FROM t_uniq_inv_sem WHERE body MATCH_ANY 'zephyr';    -- 1
DELETE FROM t_uniq_inv_sem WHERE id = 2;
SELECT COUNT(*) FROM t_uniq_inv_sem WHERE body MATCH_ANY 'doris';     -- 0
