from __future__ import annotations

from lark2didi.sync_company_pay import select_missing


def test_select_missing_company_pay() -> None:
    members = [
        {"id": "1", "status": "1", "use_company_money": 0},
        {"id": "2", "status": "1", "use_company_money": "1"},
        {"id": "3", "status": "4", "use_company_money": 0},
        {"id": "4", "status": "1"},
    ]

    active, missing = select_missing(members)

    assert [member["id"] for member in active] == ["1", "2", "4"]
    assert [member["id"] for member in missing] == ["1", "4"]
