#!/usr/bin/env python3
"""Routine Load 健康检查示例：把 SHOW ROUTINE LOAD 转成告警。

生产用法：cron/Prometheus textfile 定时执行；阈值按业务调。
注意：Statistic.errorRows 是累计值，生产告警应按周期取增量；
本脚本用累计值演示分级规则。
"""
import json
import os
import subprocess
import sys

HOST = os.environ.get("DORIS_HOST", "127.0.0.1")
PORT = os.environ.get("DORIS_PORT", "9030")
USER = os.environ.get("DORIS_USER", "root")
PASSWORD = os.environ.get("DORIS_PASSWORD", "")
DB = os.environ.get("DORIS_DB", "rl_lab")
WARN_RATIO = float(os.environ.get("WARN_RATIO", "0.01"))
CRIT_RATIO = float(os.environ.get("CRIT_RATIO", "0.05"))


def show_jobs():
    cmd = ["mysql", "-h", HOST, "-P", PORT, "-u", USER, "-B", "-D", DB,
           "-e", "SHOW ROUTINE LOAD;"]
    env = os.environ.copy()
    if PASSWORD:
        env["MYSQL_PWD"] = PASSWORD
    p = subprocess.run(cmd, text=True, capture_output=True, env=env)
    if p.returncode != 0:
        print("mysql error:", p.stderr.strip(), file=sys.stderr)
        sys.exit(2)
    lines = p.stdout.splitlines()
    if not lines:
        return []
    header = lines[0].split("\t")
    rows = []
    for line in lines[1:]:
        values = line.split("\t")
        if len(values) != len(header):
            continue
        rows.append(dict(zip(header, values)))
    return rows


def main():
    critical = 0
    for row in show_jobs():
        name = row.get("Name", "?")
        state = row.get("State", "?")
        try:
            stat = json.loads(row.get("Statistic", "{}"))
        except json.JSONDecodeError:
            stat = {}
        total = int(stat.get("totalRows", 0) or 0)
        loaded = int(stat.get("loadedRows", 0) or 0)
        errors = int(stat.get("errorRows", 0) or 0)
        ratio = (errors / total) if total else 0.0
        try:
            lag = sum(int(v) for v in json.loads(row.get("Lag", "{}")).values())
        except (json.JSONDecodeError, ValueError):
            lag = -1
        first = (row.get("FirstErrorMsg") or "").replace("\n", " ")[:160]

        reasons = []
        level = "OK"
        if state == "PAUSED":
            reasons.append("job PAUSED")
            level = "CRIT"
        if total > 0 and loaded == 0:
            reasons.append("loadedRows=0 while totalRows>0")
            level = "CRIT"
        if ratio >= CRIT_RATIO:
            reasons.append("error ratio %.1f%% >= %.1f%%" % (ratio * 100, CRIT_RATIO * 100))
            level = "CRIT"
        elif ratio >= WARN_RATIO:
            reasons.append("error ratio %.1f%% >= %.1f%%" % (ratio * 100, WARN_RATIO * 100))
            if level != "CRIT":
                level = "WARN"
        elif errors > 0:
            reasons.append("errorRows=%d" % errors)
            if level != "CRIT":
                level = "WARN"
        if lag > 0:
            reasons.append("lag=%d" % lag)
            if level == "OK":
                level = "WARN"

        if level == "CRIT":
            critical += 1
        detail = ", ".join(reasons) if reasons else "healthy"
        print("[%s] %s state=%s loaded=%d/%d errors=%d lag=%d %s" %
              (level, name, state, loaded, total, errors, lag, detail))
        if first:
            print("       first_error: %s" % first)

    sys.exit(1 if critical else 0)


if __name__ == "__main__":
    main()
