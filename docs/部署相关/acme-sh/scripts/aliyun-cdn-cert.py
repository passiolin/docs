#!/usr/bin/env python3
"""阿里云 CDN 证书上传绑定：SetCdnDomainSSLCertificate（CertType=upload）。

用法:
  aliyun-cdn-cert.py --cert fullchain.pem --key key.pem --domains "a.example.com b.example.com"

凭据从环境变量 CDN_Ali_Key / CDN_Ali_Secret 读取，未设置时回退 Ali_Key / Ali_Secret。
"""
import argparse
import base64
import hashlib
import hmac
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API_ENDPOINT = "https://cdn.aliyuncs.com/"
API_VERSION = "2018-05-10"


def percent_encode(value):
    return urllib.parse.quote(str(value), safe="~")


def sign(params, secret):
    canonical = "&".join(
        f"{percent_encode(k)}={percent_encode(v)}" for k, v in sorted(params.items())
    )
    string_to_sign = "POST&%2F&" + percent_encode(canonical)
    digest = hmac.new(
        (secret + "&").encode("utf-8"),
        string_to_sign.encode("utf-8"),
        hashlib.sha1,
    ).digest()
    return base64.b64encode(digest).decode("ascii")


def call(action, params, key_id, key_secret, timeout=30):
    payload = {
        "AccessKeyId": key_id,
        "Action": action,
        "Format": "JSON",
        "SignatureMethod": "HMAC-SHA1",
        "SignatureNonce": f"{int(time.time() * 1000)}{os.getpid()}",
        "SignatureVersion": "1.0",
        "Timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "Version": API_VERSION,
    }
    payload.update(params)
    payload["Signature"] = sign(payload, key_secret)
    body = urllib.parse.urlencode(payload).encode("utf-8")
    req = urllib.request.Request(
        API_ENDPOINT,
        data=body,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cert", required=True, help="PEM 证书（fullchain）")
    parser.add_argument("--key", required=True, help="PEM 私钥")
    parser.add_argument("--domains", required=True, help="CDN 加速域名，空格或逗号分隔")
    args = parser.parse_args()

    key_id = os.environ.get("CDN_Ali_Key") or os.environ.get("Ali_Key", "")
    key_secret = os.environ.get("CDN_Ali_Secret") or os.environ.get("Ali_Secret", "")
    if not key_id or not key_secret:
        print("缺少环境变量 CDN_Ali_Key/CDN_Ali_Secret 或 Ali_Key/Ali_Secret", file=sys.stderr)
        return 2

    with open(args.cert, encoding="utf-8") as fh:
        cert_pem = fh.read()
    with open(args.key, encoding="utf-8") as fh:
        key_pem = fh.read()

    domains = [d for d in args.domains.replace(",", " ").split() if d]
    if not domains:
        print("未指定 CDN 域名", file=sys.stderr)
        return 2

    cert_name = os.environ.get("CDN_CERT_NAME") or f"acme-{time.strftime('%Y%m%d-%H%M%S')}"
    failed = 0
    for domain in domains:
        params = {
            "DomainName": domain,
            "CertName": cert_name,
            "CertType": "upload",
            "SSLPub": cert_pem,
            "SSLPri": key_pem,
            "SSLProtocol": "on",
        }
        try:
            resp = call("SetCdnDomainSSLCertificate", params, key_id, key_secret)
            print(f"{domain}: 绑定成功 {json.dumps(resp, ensure_ascii=False)}")
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")
            print(f"{domain}: 绑定失败 HTTP {exc.code} {detail}", file=sys.stderr)
            failed += 1
        except Exception as exc:  # noqa: BLE001
            print(f"{domain}: 绑定失败 {exc}", file=sys.stderr)
            failed += 1

    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
