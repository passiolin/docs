#!/bin/bash
# Routine Load 实验消息生产脚本（Kafka console producer）
# 用法：KAFKA_HOME=/opt/kafka BROKER=10.10.12.141:9092 ./produce.sh
# 注意：offset 实验要求先生产 rl-offset，再创建 rl_offset_default；否则默认 OFFSET_END 会跳过历史消息。
set -euo pipefail

KAFKA_HOME="${KAFKA_HOME:-/opt/kafka}"
BROKER="${BROKER:-10.10.12.141:9092}"

produce() {
  local topic="$1"
  "$KAFKA_HOME/bin/kafka-console-producer.sh" --bootstrap-server "$BROKER" --topic "$topic"
}

# ── JSON 日期格式 ──
produce rl-json <<'EOF'
{"id":1,"event_date":"2026-12-10","event_time":"2026-12-10 12:34:56","amount":12.34,"status":"ok","payload":"std"}
{"id":2,"event_date":"2026-12-11","event_time":"2026-12-11T12:34:56","amount":13.34,"status":"ok","payload":"iso-t"}
{"id":3,"event_date":"2026-12-12","event_time":"2026-12-12T12:34:56Z","amount":14.34,"status":"ok","payload":"iso-z"}
{"id":4,"event_date":"2026-12-13","event_time":"2026-12-13T12:34:56+08:00","amount":15.34,"status":"ok","payload":"iso-offset"}
{"id":5,"event_date":"2026-12-14 00:00:00","event_time":"2026-12-14 00:00:00","amount":16.34,"status":"ok","payload":"date-full"}
{"id":6,"event_date":1765756800000,"event_time":1765756800000,"amount":17.34,"status":"ok","payload":"epoch-ms"}
{"id":7,"event_date":null,"event_time":null,"amount":18.34,"status":"ok","payload":"null"}
{"id":8,"event_date":"","event_time":"","amount":19.34,"status":"ok","payload":"empty"}
{"id":9,"event_date":"2026-13-40","event_time":"not-a-date","amount":20.34,"status":"ok","payload":"bad"}
{"id":10,"event_date":"2026/12/10","event_time":"2026/12/10 12:34:56","amount":21.34,"status":"ok","payload":"slash"}
{"id":11,"event_date":"2026-12-10","event_time":"2026-12-10 12:34:56.789","amount":22.34,"status":"ok","payload":"millis"}
{"id":12,"event_date":"2026-12-10","event_time":"2026-12-10 12:34:56 UTC","amount":23.34,"status":"ok","payload":"utc-suffix"}
{"id":14,"event_date":"2026-12-16T00:00:00","event_time":"2026-12-16T00:00:00","amount":24.34,"status":"ok","payload":"iso-date-t"}
{"id":15,"event_date":"2026-12-17T00:00:00Z","event_time":"2026-12-17T00:00:00Z","amount":25.34,"status":"ok","payload":"iso-date-z"}
{"id":16,"event_date":"2026-12-18","event_time":"2026-12-18","amount":26.34,"status":"ok","payload":"date-only-time"}
EOF

# ── CSV：默认分隔符是 TAB，不能写 column_separator ──
printf "1\t2026-12-10\t2026-12-10 12:34:56\t12.34\tok\n2\t2026-12-11\t2026-12-11T12:34:56\t13.34\tok\n3\t2026-12-12\t2026-12-12T12:34:56Z\t14.34\tok\n4\t2026-12-13\t2026-12-13T12:34:56+08:00\t15.34\tok\n5\t2026-12-14\t2026-12-14 00:00:00\t16.34\tok\n6\t2026/12/15\t2026/12/15 12:34:56\t17.34\tok\n7\t\t\t18.34\tok\n8\t2026-13-40\tnot-a-date\t19.34\tok\n9\t2026-12-10\t2026-12-10 12:34:56.789\t20.34\tok\n10\t2026-12-10\t2026-12-10 12:34:56 UTC\t21.34\tok\n11\tok\t2026-12-16 12:34:56\t22.34\t2026-12-16\n" | produce rl-csv

# ── schema 变更：初始两行 + 加列后的 extra 行 ──
produce rl-schema <<'EOF'
{"id":1,"event_date":"2026-12-10","event_time":"2026-12-10 12:00:00","amount":10.10,"status":"ok"}
{"id":2,"event_date":"2026-12-11","event_time":"2026-12-11 12:00:00","amount":20.20,"status":"ok"}
{"id":3,"event_date":"2026-12-12","event_time":"2026-12-12 12:00:00","amount":30.30,"status":"ok","extra":"new"}
{"id":4,"event_date":"2026-12-13","event_time":"2026-12-13 12:00:00","amount":40.40,"status":"ok","extra":"mapped"}
{"id":5,"event_date":"2026-12-14","event_time":"2026-12-14 12:00:00","amount":50.50,"status":"ok","extra":"after-drop"}
EOF

# ── offset：必须在创建 default job 之前生产 ──
produce rl-offset <<'EOF'
{"id":101,"event_date":"2026-12-01","event_time":"2026-12-01 01:00:00","amount":1.01,"status":"before-job"}
{"id":102,"event_date":"2026-12-02","event_time":"2026-12-02 02:00:00","amount":2.02,"status":"before-job"}
{"id":103,"event_date":"2026-12-03","event_time":"2026-12-03 03:00:00","amount":3.03,"status":"before-job"}
EOF

# ── strict 与 max_error_number=0 ──
produce rl-strict <<'EOF'
{"id":1,"event_date":"2026-12-10","event_time":"2026-12-10 12:34:56","amount":12.34,"status":"ok","payload":"std"}
{"id":2,"event_date":"2026-12-11","event_time":"2026-12-11T12:34:56","amount":13.34,"status":"ok","payload":"iso-t"}
{"id":3,"event_date":"2026-12-12","event_time":"2026-12-12T12:34:56Z","amount":14.34,"status":"ok","payload":"iso-z"}
{"id":4,"event_date":"2026-12-13","event_time":"2026-12-13T12:34:56+08:00","amount":15.34,"status":"ok","payload":"iso-offset"}
{"id":5,"event_date":"2026-12-14 00:00:00","event_time":"2026-12-14 00:00:00","amount":16.34,"status":"ok","payload":"date-full"}
{"id":6,"event_date":1765756800000,"event_time":1765756800000,"amount":17.34,"status":"ok","payload":"epoch-ms"}
{"id":7,"event_date":null,"event_time":null,"amount":18.34,"status":"ok","payload":"null"}
{"id":8,"event_date":"","event_time":"","amount":19.34,"status":"ok","payload":"empty"}
{"id":9,"event_date":"2026-13-40","event_time":"not-a-date","amount":20.34,"status":"ok","payload":"bad"}
{"id":10,"event_date":"2026/12/10","event_time":"2026/12/10 12:34:56","amount":21.34,"status":"ok","payload":"slash"}
{"id":11,"event_date":"2026-12-10","event_time":"2026-12-10 12:34:56.789","amount":22.34,"status":"ok","payload":"millis"}
{"id":12,"event_date":"2026-12-10","event_time":"2026-12-10 12:34:56 UTC","amount":23.34,"status":"ok","payload":"utc-suffix"}
EOF

produce rl-fail <<'EOF'
{"id":1,"event_date":"bad-date","event_time":"2026-12-10 12:00:00","amount":1.00,"status":"bad"}
EOF

echo "produced"
