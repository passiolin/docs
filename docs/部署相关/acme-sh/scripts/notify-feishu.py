#!/usr/bin/env python3
"""发送飞书交互卡片，支持可选签名校验与 11232 限流重试。"""
import argparse
import base64
import datetime as dt
import hashlib
import hmac
import json
import os
import sys
import time
import urllib.error
import urllib.request

MAX_ATTEMPTS = 4


def gen_sign(secret):
    ts = str(int(time.time()))
    string_to_sign = f"{ts}\n{secret}"
    digest = hmac.new(string_to_sign.encode("utf-8"), b"", hashlib.sha256).digest()
    return ts, base64.b64encode(digest).decode("ascii")


def build_payload(title, content, status, secret):
    template = "green" if status == "success" else "red"
    now = dt.datetime.now(dt.timezone(dt.timedelta(hours=8))).strftime("%Y-%m-%d %H:%M:%S")
    payload = {
        "msg_type": "interactive",
        "card": {
            "config": {"wide_screen_mode": True},
            "header": {
                "template": template,
                "title": {"tag": "plain_text", "content": title},
            },
            "elements": [
                {"tag": "div", "text": {"tag": "plain_text", "content": content}},
                {"tag": "hr"},
                {
                    "tag": "note",
                    "elements": [
                        {"tag": "plain_text", "content": f"acme.sh · {now} CST"}
                    ],
                },
            ],
        },
    }
    if secret:
        ts, sign = gen_sign(secret)
        payload["timestamp"] = ts
        payload["sign"] = sign
    return payload


def send(webhook, payload):
    body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(
        webhook, data=body, headers={"Content-Type": "application/json"}, method="POST"
    )
    with urllib.request.urlopen(req, timeout=15) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--status", choices=["success", "failure"], required=True)
    parser.add_argument("--title", required=True)
    parser.add_argument("--content", required=True)
    args = parser.parse_args()

    webhook = os.environ.get("FEISHU_WEBHOOK", "").strip()
    if not webhook:
        print("缺少环境变量 FEISHU_WEBHOOK", file=sys.stderr)
        return 2
    secret = os.environ.get("FEISHU_SECRET", "").strip()

    payload = build_payload(args.title, args.content, args.status, secret)
    last_error = ""
    for attempt in range(1, MAX_ATTEMPTS + 1):
        try:
            result = send(webhook, payload)
        except urllib.error.HTTPError as exc:
            last_error = f"HTTP {exc.code}: {exc.read().decode('utf-8', 'replace')}"
        except Exception as exc:  # noqa: BLE001
            last_error = str(exc)
        else:
            code = result.get("code", result.get("StatusCode", 0))
            if code == 0:
                print("飞书通知已发送")
                return 0
            last_error = json.dumps(result, ensure_ascii=False)
            if code == 11232:
                time.sleep(2 * attempt)
                continue
        if attempt < MAX_ATTEMPTS:
            time.sleep(2 * attempt)

    print(f"飞书通知发送失败: {last_error}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
