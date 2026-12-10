#!/usr/bin/env python3
"""生成 Doris 表模型 / 索引实验数据（固定种子，可直接重跑）。"""
import os
import random
from datetime import datetime, timedelta

OUT = os.environ.get("OUT", "/opt/doris-lab/data")
N_ORDERS = int(os.environ.get("N_ORDERS", "5000000"))
N_DOCS = int(os.environ.get("N_DOCS", "1000000"))
N_CN = int(os.environ.get("N_CN", "500000"))
BASE = datetime(2026, 1, 1, 0, 0, 0)
rng = random.Random(42)


def chunk_write(f, lines):
    f.write("".join(lines))


def main():
    os.makedirs(OUT, exist_ok=True)
    small = os.path.join(OUT, "small")
    os.makedirs(small, exist_ok=True)

    orders_path = os.path.join(OUT, "orders.csv")
    agg_path = os.path.join(OUT, "agg.csv")
    with open(orders_path, "w", encoding="utf-8") as fo, \
            open(agg_path, "w", encoding="utf-8") as fa:
        buf_o, buf_a = [], []
        for i in range(1, N_ORDERS + 1):
            city = "city_%02d" % ((i - 1) // 100_000 % 50)
            category = "cat_%02d" % ((i - 1) // 250_000 % 20)
            uid = rng.randint(1, 100_000)
            product = "product_%04d" % rng.randrange(1000)
            amount = round(10.0 + ((i - 1) / N_ORDERS) * 1000.0 + rng.random() * 5.0, 2)
            ts = BASE + timedelta(seconds=i - 1)
            ts_s = ts.strftime("%Y-%m-%d %H:%M:%S")
            dt_s = ts.strftime("%Y-%m-%d")
            if i <= 100_000:
                desc = ("commonterm rareterm order record batch_%02d "
                        "product %s amount %.2f") % ((i - 1) // 100_000, product, amount)
            else:
                desc = ("commonterm order record batch_%02d "
                        "product %s amount %.2f") % ((i - 1) // 100_000, product, amount)
            is_paid = (i - 1) % 2
            buf_o.append("%d|%d|%s|%s|%s|%s|%.2f|%s|%d\n" % (
                i, uid, city, category, product, desc, amount, ts_s, is_paid))
            buf_a.append("%s|%s|%s|%.2f|%.2f|%s|1\n" % (
                city, dt_s, category, amount, amount, product))
            if len(buf_o) >= 10000:
                chunk_write(fo, buf_o)
                chunk_write(fa, buf_a)
                buf_o.clear()
                buf_a.clear()
            if i % 1_000_000 == 0:
                print("orders", i, flush=True)
        chunk_write(fo, buf_o)
        chunk_write(fa, buf_a)

    docs_path = os.path.join(OUT, "docs_en.csv")
    with open(docs_path, "w", encoding="utf-8") as f:
        buf = []
        for i in range(1, N_DOCS + 1):
            if i <= 100_000:
                title = "doris inverted index database"
            elif i <= 101_000:
                title = "index inverted doris database"
            elif i <= 500_000:
                title = "doris inverted database"
            elif i <= 800_000:
                title = "doris index database"
            else:
                title = "doris database"
            if i <= 500:
                title += " quasar"
            if 900_001 <= i <= 901_000:
                title += " zephyr"
            body = "commonterm body doc %d" % i
            if i <= 10_000:
                body += " rarebody"
            if 900_001 <= i <= 901_000:
                body += " zephyr"
            if 300_001 <= i <= 300_100:
                body += " " + ("x" * 300)
            category = "cat_%d" % (i % 10)
            amount = round(rng.uniform(1, 1000), 2)
            ts = (BASE + timedelta(seconds=i)).strftime("%Y-%m-%d %H:%M:%S")
            buf.append("%d|%s|%s|%s|%.2f|%s\n" % (i, title, body, category, amount, ts))
            if len(buf) >= 10000:
                chunk_write(f, buf)
                buf.clear()
            if i % 200_000 == 0:
                print("docs_en", i, flush=True)
        chunk_write(f, buf)

    cn_path = os.path.join(OUT, "docs_cn.csv")
    with open(cn_path, "w", encoding="utf-8") as f:
        buf = []
        for i in range(1, N_CN + 1):
            if i <= 50_000:
                title = "数据库 倒排索引 性能优化"
            elif i <= 60_000:
                title = "倒排索引 数据库 性能优化"
            elif i <= 100_000:
                title = "数据库 性能优化 倒排索引"
            elif i <= 250_000:
                title = "数据库 的 倒排索引"
            else:
                title = "数据库 性能优化"
            body = "中文语料 文档 %d 数据库 倒排索引 性能优化" % i
            buf.append("%d|%s|%s\n" % (i, title, body))
            if len(buf) >= 10000:
                chunk_write(f, buf)
                buf.clear()
            if i % 100_000 == 0:
                print("docs_cn", i, flush=True)
        chunk_write(f, buf)

    # 中文分词歧义样本，追加到 fine / coarse 两张表
    with open(os.path.join(OUT, "cn_seg.csv"), "w", encoding="utf-8") as f:
        f.write("900001|南京市长江大桥|南京市长江大桥\n")
        f.write("900002|研究生命起源|研究生命起源\n")
        f.write("900003|数据库性能优化|数据库性能优化\n")
        f.write("900004|倒排索引查询优化|倒排索引查询优化\n")
        f.write("900005|中华人民共和国|中华人民共和国\n")

    def w(name, text):
        with open(os.path.join(small, name), "w", encoding="utf-8") as f:
            f.write(text)

    w("dup_sem.csv", "1|10\n1|20\n1|30\n")
    w("agg_sem.csv", "1|10|10|A|A\n1|20|20|B|\\N\n1|30|30|B|C\n")
    w("agg_sem_extra.csv", "2|10|10|X|X\n2|20|20|Y|\\N\n")
    w("like_sem.csv", "".join(
        "%d|%s\n" % (i, "doristo" if i <= 100 else "doris") for i in range(1, 1001)))
    w("case_sem.csv", "".join(
        "%d|%s|%s\n" % (i, "DORIS" if i % 2 == 0 else "doris",
                        "DORIS" if i % 2 == 0 else "doris") for i in range(1, 201)))
    w("ignore_sem.csv", "1|hello\n2|%s\n3|%s\n" % ("x" * 300, "y" * 600))
    w("nophrase_sem.csv", "1|doris inverted index\n2|doris inverted index\n")
    w("slop_sem.csv",
      "1|doris inverted index\n"
      "2|doris inverted the index\n"
      "3|index inverted doris\n"
      "4|doris index inverted\n"
      "5|doris inverted big index\n"
      "6|doris inverted index extra\n")
    w("stop_sem.csv", "1|the is doris|the is doris\n2|doris index|doris index\n")
    w("uniq_inv_sem.csv", "1|doris inverted index\n2|doris index\n3|database index\n")
    w("bad_float.csv", "1|1.1\n2|2.2\n3|3.3\n")
    w("bad_mor.csv", "1|doris\n2|inverted\n")
    w("prefix_varchar.csv", "".join(
        "n%04d|%d|%d\n" % (i, i, i % 10) for i in range(1, 1001)))
    w("uniq_update.csv", "".join(
        "%d|9999.99\n" % i for i in range(1, 1001)))

    # 10 万行整行更新：MoW / MoR 同口径
    with open(os.path.join(OUT, "orders.csv"), "r", encoding="utf-8") as src, \
            open(os.path.join(small, "mor_update.csv"), "w", encoding="utf-8") as dst:
        for i, line in enumerate(src):
            if i >= 100_000:
                break
            parts = line.rstrip("\n").split("|")
            parts[6] = "%.2f" % (float(parts[6]) + 1000.0)
            dst.write("|".join(parts) + "\n")

    # sequence column：100 行整行更新，old=0 / new=2
    with open(os.path.join(OUT, "orders.csv"), "r", encoding="utf-8") as src:
        rows = [next(src).rstrip("\n").split("|") for _ in range(100)]
    for ver, name in ((0, "seq_update_old.csv"), (2, "seq_update_new.csv")):
        with open(os.path.join(small, name), "w", encoding="utf-8") as dst:
            for parts in rows:
                p = list(parts)
                p[6] = "%.2f" % (float(p[6]) + (100.0 if ver == 0 else 200.0))
                p.append(str(ver))
                dst.write("|".join(p) + "\n")

    print("done", flush=True)


if __name__ == "__main__":
    main()
