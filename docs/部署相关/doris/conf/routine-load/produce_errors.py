#!/usr/bin/env python3
"""生成错误处理策略实验的 100 行消息；每行 1 条，坏行集中在开头。

用法：
  python3 produce_errors.py
然后：
  cat /tmp/rl-soft.txt | kafka-console-producer.sh --topic rl-soft
"""
import json


def write(path, bad):
    with open(path, "w", encoding="utf-8") as f:
        for i in range(1, 101):
            event_date = "bad-date" if i <= bad else "2026-12-01"
            event_time = "not-a-time" if i <= bad else "2026-12-01 00:00:00"
            row = {
                "id": i,
                "event_date": event_date,
                "event_time": event_time,
                "amount": i,
                "status": event_date,
            }
            f.write(json.dumps(row, ensure_ascii=False) + "\n")


write("/tmp/rl-soft.txt", 5)     # 5% 坏行
write("/tmp/rl-hard.txt", 20)    # 20% 坏行
write("/tmp/rl-allbad.txt", 100)  # 100% 坏行
write("/tmp/rl-abs.txt", 11)     # 11 条坏行，验证 max_error_number=10
print("written")
