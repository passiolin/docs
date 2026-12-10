#!/usr/bin/env python3
import html
import json
import re
import subprocess
import sys
import time

FE = "http://127.0.0.1:8030"
MYSQL = ["mysql", "-h127.0.0.1", "-P9030", "-uroot", "-N"]


def run_sql(sql):
    cmd = MYSQL + ["-e", "SET enable_profile=true; SET enable_sql_cache=false; " + sql]
    p = subprocess.run(cmd, text=True, capture_output=True)
    if p.returncode != 0:
        print("SQL_ERROR:", p.stderr.strip())
        return None
    return p.stdout.strip()


def norm(s):
    return re.sub(r"\s+", " ", s).strip().rstrip(";").lower()


def latest_profile(sql):
    p = subprocess.run(["curl", "-s", "-u", "root:", FE + "/rest/v1/query_profile"],
                       text=True, capture_output=True)
    try:
        obj = json.loads(p.stdout)
        rows = obj["data"]["rows"]
        target = norm(sql)
        for row in rows:
            if norm(row.get("Sql Statement", "")) == target:
                return row["Profile ID"]
        return rows[0]["Profile ID"] if rows else None
    except Exception:
        return None


def profile_text(pid):
    p = subprocess.run(["curl", "-s", "-u", "root:", FE + "/rest/v1/query_profile/" + pid],
                       text=True, capture_output=True)
    try:
        data = json.loads(p.stdout)["data"]
    except Exception:
        return p.stdout
    data = html.unescape(data)
    data = re.sub(r"</?br\s*/?>", "\n", data)
    return data.replace("\xa0", " ")


def main():
    if len(sys.argv) < 2:
        print("usage: profile_query.py '<sql>'")
        sys.exit(2)
    sql = sys.argv[1]
    out = run_sql(sql)
    if out is None:
        sys.exit(1)
    print("RESULT:")
    print(out)
    time.sleep(2.0)
    pid = latest_profile(sql)
    if not pid:
        print("NO_PROFILE")
        return
    time.sleep(1.5)
    text = profile_text(pid)
    print("PROFILE_ID:", pid)
    for line in text.splitlines()[:25]:
        if "Total:" in line:
            print("PROFILE_TOTAL:", line.strip())
            break
    keys = [
        "ScanRows", "ScanBytes", "RowsRead", "RowsReturned",
        "RowsKeyRangeFiltered", "RowsBloomFilterFiltered",
        "RowsInvertedIndexFiltered", "RowsZoneMapFiltered",
        "InvertedIndex", "ZoneMap", "BloomFilter", "BitmapIndex",
        "QueryTime", "PeakMemoryUsage",
    ]
    seen = set()
    for line in text.splitlines():
        s = line.strip()
        if not s or s in seen:
            continue
        if any(k in s for k in keys):
            seen.add(s)
            print(s)


if __name__ == "__main__":
    main()
