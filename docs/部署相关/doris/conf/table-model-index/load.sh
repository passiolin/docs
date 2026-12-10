#!/bin/bash
# Doris 4.0.8 表模型 / 索引实验数据导入脚本
# 依赖：curl、jq、mysql client
# 前置：schema.sql 已执行；数据由 gen_data.py 生成
set -euo pipefail

FE="${FE:-127.0.0.1:8030}"
DATA="${DATA:-/opt/doris-lab/data}"
LOG="${LOG:-/opt/doris-lab/load_progress.log}"
STAMP="$(date +%s)_$$"

load() {
  local table="$1"
  local file="$2"
  local label="$3"
  shift 3
  local resp status rows ms err
  resp=$(curl -sS --location-trusted -u root: \
    -H "column_separator:|" \
    -H "label:${label}" \
    -H "expect:100-continue" \
    "$@" \
    -T "$file" --max-time 900 \
    "http://${FE}/api/demo/${table}/_stream_load")
  status=$(printf '%s' "$resp" | jq -r '.Status // .status // empty')
  rows=$(printf '%s' "$resp" | jq -r '.NumberLoadedRows // .NumberTotalRows // 0')
  ms=$(printf '%s' "$resp" | jq -r '.LoadTimeMs // 0')
  err=$(printf '%s' "$resp" | jq -r '.ErrorURL // empty')
  if [ "$status" != "Success" ] && [ "$status" != "Publish Timeout" ]; then
    echo "FAILED table=$table label=$label status=$status rows=$rows ms=$ms err=$err" | tee -a "$LOG"
    printf '%s\n' "$resp" | tee -a "$LOG"
    return 1
  fi
  echo "OK table=$table label=$label rows=$rows ms=$ms status=$status" | tee -a "$LOG"
}

parts="00 01 02 03 04 05 06 07 08 09"

# 按批切分，保证每张表有多个 rowset / segment
[ -f "$DATA/orders_part_00" ] || \
  split -l 500000 -d -a 2 "$DATA/orders.csv" "$DATA/orders_part_"
[ -f "$DATA/docs_en_part_00" ] || \
  split -l 250000 -d -a 2 "$DATA/docs_en.csv" "$DATA/docs_en_part_"
[ -f "$DATA/docs_cn_part_00" ] || \
  split -l 250000 -d -a 2 "$DATA/docs_cn.csv" "$DATA/docs_cn_part_"

# 500 万订单：明细、索引对照、Bloom、NGram、三种 UNIQUE
for i in $parts; do load t_dup        "$DATA/orders_part_$i" "dup_${STAMP}_$i"; done
for i in $parts; do load t_idx_base   "$DATA/orders_part_$i" "base_${STAMP}_$i"; done
for i in $parts; do load t_idx_bloom  "$DATA/orders_part_$i" "bloom_${STAMP}_$i"; done
for i in $parts; do load t_idx_ngram  "$DATA/orders_part_$i" "ngram_${STAMP}_$i"; done
for i in $parts; do load t_uniq_mow   "$DATA/orders_part_$i" "mow_${STAMP}_$i"; done
for i in $parts; do load t_uniq_mor   "$DATA/orders_part_$i" "mor_${STAMP}_$i"; done
for i in $parts; do load t_uniq_row   "$DATA/orders_part_$i" "row_${STAMP}_$i"; done

# 聚合模型：同一份订单按 city/dt/category 聚合
load t_agg "$DATA/agg.csv" "agg_${STAMP}"

# 1M 英文文档：倒排主表、无索引对照、phrase 开关对照、显式 V3
for i in 00 01 02 03; do load t_inv_en            "$DATA/docs_en_part_$i" "inven_${STAMP}_$i"; done
for i in 00 01 02 03; do load t_inv_build         "$DATA/docs_en_part_$i" "invbuild_${STAMP}_$i"; done
for i in 00 01 02 03; do load t_inv_nophrase_big  "$DATA/docs_en_part_$i" "invnpbig_${STAMP}_$i"; done
for i in 00 01 02 03; do load t_inv_v3            "$DATA/docs_en_part_$i" "invv3_${STAMP}_$i"; done

# 500k 中文文档：fine / coarse，再追加 5 条分词歧义样本
for i in 00 01; do load t_inv_cn        "$DATA/docs_cn_part_$i" "invcn_${STAMP}_$i"; done
for i in 00 01; do load t_inv_cn_coarse "$DATA/docs_cn_part_$i" "invcnc_${STAMP}_$i"; done
load t_inv_cn        "$DATA/cn_seg.csv" "invcnseg_${STAMP}"
load t_inv_cn_coarse "$DATA/cn_seg.csv" "invcncseg_${STAMP}"

# 小表
load t_dup_sem          "$DATA/small/dup_sem.csv"        "dupsem_${STAMP}"
load t_agg_sem          "$DATA/small/agg_sem.csv"        "aggsem_${STAMP}"
load t_agg_sem          "$DATA/small/agg_sem_extra.csv"  "aggsemx_${STAMP}"
load t_inv_like_sem     "$DATA/small/like_sem.csv"       "likesem_${STAMP}"
load t_inv_case_sem     "$DATA/small/case_sem.csv"       "casesem_${STAMP}"
load t_inv_ignore_sem   "$DATA/small/ignore_sem.csv"     "ignoresem_${STAMP}"
load t_inv_nophrase_sem "$DATA/small/nophrase_sem.csv"   "nophrasesem_${STAMP}"
load t_inv_slop_sem     "$DATA/small/slop_sem.csv"       "slopsem_${STAMP}"
load t_inv_stop_sem     "$DATA/small/stop_sem.csv"       "stopsem_${STAMP}"
load t_uniq_inv_sem     "$DATA/small/uniq_inv_sem.csv"   "uniqinvsem_${STAMP}"
load t_bad_float        "$DATA/small/bad_float.csv"      "badfloat_${STAMP}"
load t_bad_mor          "$DATA/small/bad_mor.csv"        "badmor_${STAMP}"
load t_prefix_varchar   "$DATA/small/prefix_varchar.csv" "prefixv_${STAMP}"

# 5M 行灌 sequence 表，初始 ver=1
mysql -h127.0.0.1 -P9030 -uroot \
  -e "INSERT INTO demo.t_uniq_seq SELECT *, 1 FROM demo.t_dup;" 2>/dev/null
echo "OK insert t_uniq_seq from t_dup" | tee -a "$LOG"

# 100k 整行更新：MoW / MoR 同口径
load t_uniq_mor "$DATA/small/mor_update.csv" "morupd_${STAMP}"
load t_uniq_mow "$DATA/small/mor_update.csv" "mowupd_${STAMP}"

# sequence：先 ver=2 再 ver=0，旧版本不能覆盖新版本
load t_uniq_seq "$DATA/small/seq_update_new.csv" "seqnew_${STAMP}"
load t_uniq_seq "$DATA/small/seq_update_old.csv" "seqold_${STAMP}"

# 部分列更新：只传 order_id + amount
load t_uniq_mow "$DATA/small/uniq_update.csv" "mowpart_${STAMP}" \
  -H "partial_columns:true" -H "columns:order_id,amount"

echo "ALL_LOAD_DONE" | tee -a "$LOG"
