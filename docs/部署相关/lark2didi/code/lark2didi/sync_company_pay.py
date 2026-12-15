from __future__ import annotations

import argparse
import json
import time
from datetime import datetime
from pathlib import Path

from .config import ConfigError, DidiConfig
from .didi import DidiClient, DidiError
from .didi_write import (
    DidiMemberNotEditableError,
    DidiMemberWriter,
)
from .notify import send_card_safe

LOG_DIR = Path(__file__).resolve().parent.parent / "logs"


def _write_audit(handle, **record) -> None:
    record["ts"] = datetime.now().isoformat(timespec="seconds")
    handle.write(json.dumps(record, ensure_ascii=False) + "\n")
    handle.flush()


def _company_pay_enabled(member: dict) -> bool:
    return str(member.get("use_company_money") or "0") == "1"


def select_missing(
    members: list[dict],
) -> tuple[list[dict], list[dict]]:
    active = [
        member
        for member in members
        if str(member.get("status") or "") == "1"
    ]
    missing = [
        member for member in active if not _company_pay_enabled(member)
    ]
    return active, missing


def main() -> int:
    parser = argparse.ArgumentParser(
        description="检查并开启滴滴在职员工的企业支付（默认 dry-run）"
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="真正提交 use_company_money=1；不加只输出清单",
    )
    parser.add_argument(
        "--allow-mass",
        action="store_true",
        help="开启人数超过上限时仍允许执行",
    )
    parser.add_argument(
        "--max-count",
        type=int,
        default=20,
        help="单轮开启人数硬上限，默认 20",
    )
    parser.add_argument(
        "--max-ratio",
        type=float,
        default=0.3,
        help="单轮开启人数占在职人数比例上限，默认 0.3",
    )
    args = parser.parse_args()

    try:
        config = DidiConfig.load()
    except ConfigError as exc:
        print(f"配置错误: {exc}")
        return 1

    try:
        with DidiClient(config) as client:
            client.authorize()
            _, members = client.snapshot()
    except DidiError as exc:
        print(f"拉取失败: {exc}")
        return 2

    active, missing = select_missing(members)
    enabled = len(active) - len(missing)
    limit = max(args.max_count, int(len(active) * args.max_ratio))

    print(f"模式: {'APPLY（开启企业支付）' if args.apply else 'DRY-RUN（不写入）'}")
    print(
        f"滴滴总人数: {len(members)} | 在职: {len(active)} | "
        f"已开企业支付: {enabled} | 未开: {len(missing)}"
    )
    print(f"单轮开启上限: {limit} 人")

    if missing:
        print("未开企业支付名单:")
        for member in missing:
            print(
                f"  - {member.get('realname')} "
                f"| 滴滴ID={member.get('id')} "
                f"| 部门={member.get('budget_center_id')}"
            )
    else:
        print("在职员工的企业支付状态全部正常。")

    if not args.apply:
        print("未执行任何写操作；确认后加 --apply。")
        return 0

    if not missing:
        return 0

    if len(missing) > limit and not args.allow_mass:
        send_card_safe(
            "lark2didi：企业支付开启未执行",
            [
                f"未开企业支付 {len(missing)} 人，超过单轮上限 {limit} 人；"
                "确认后请手动加 --allow-mass。"
            ],
            template="orange",
        )
        print(
            f"中止: 需要开启 {len(missing)} 人，超过上限 {limit}。"
            "确认后加 --allow-mass。"
        )
        return 3

    LOG_DIR.mkdir(parents=True, exist_ok=True)
    log_path = LOG_DIR / f"company-pay-{datetime.now():%Y%m%d}.jsonl"
    done = 0
    already_left = 0
    failed = 0
    opened_names: list[str] = []
    failure_notifications: list[str] = []

    with log_path.open("a", encoding="utf-8") as audit:
        log_path.chmod(0o600)
        with DidiMemberWriter(config) as writer:
            for member in missing:
                member_id = str(member.get("id") or "")
                try:
                    writer.enable_company_pay(member_id=member_id)
                except DidiMemberNotEditableError as exc:
                    already_left += 1
                    _write_audit(
                        audit,
                        action="enable_company_pay",
                        status="not_editable",
                        member_id=member_id,
                        name=member.get("realname"),
                        errno=exc.errno,
                        errmsg=exc.errmsg,
                    )
                    continue
                except DidiError as exc:
                    failed += 1
                    failure_notifications.append(
                        f"{member.get('realname')}: {exc.errmsg}"
                    )
                    print(f"失败: {member.get('realname')} -> {exc}")
                    _write_audit(
                        audit,
                        action="enable_company_pay",
                        status="failed",
                        member_id=member_id,
                        name=member.get("realname"),
                        errno=exc.errno,
                        errmsg=exc.errmsg,
                        request_id=exc.request_id,
                    )
                    continue

                done += 1
                opened_names.append(str(member.get("realname") or member_id))
                print(f"已开启企业支付: {member.get('realname')}")
                _write_audit(
                    audit,
                    action="enable_company_pay",
                    status="enabled",
                    member_id=member_id,
                    name=member.get("realname"),
                )
                time.sleep(0.25)

    print()
    print(
        f"完成: 开启 {done} | 不可编辑 {already_left} | 失败 {failed} "
        f"| 审计日志 {log_path}"
    )
    if opened_names:
        send_card_safe(
            f"lark2didi：企业支付已开启 {len(opened_names)} 人",
            opened_names,
            template="green",
            note=f"不可编辑 {already_left} | 失败 {failed}",
        )
    if failure_notifications:
        send_card_safe(
            "lark2didi：企业支付开启失败",
            failure_notifications,
            template="red",
        )
    return 0 if failed == 0 else 3


if __name__ == "__main__":
    raise SystemExit(main())
