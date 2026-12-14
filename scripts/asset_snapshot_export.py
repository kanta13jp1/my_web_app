#!/usr/bin/env python3
"""資産スナップショット書き出し（読み取り専用）。

Supabase の資産データ（cfo_assets と負債の月次状態）を PostgREST 経由で読み、
報告ジョブ向けの JSON スナップショットを生成する。

設計メモ: docs 相当の背景は PR 説明を参照。要点:
- 残高の源泉は public.cfo_assets（口座名ごとの観測ログ）。口座ごとに最新行が現在残高。
- 合計はアプリ（AssetLiabilityPlanningService.buildWorkbook）と同一式:
  総資産 = Σ(残高>0)、総負債 = Σ(残高<0)、純資産 = その和。
- 負債の支払日・年率・最低返済率はアプリの _classifyAccount を移植した分類表で付与する。
  予定額は payment_overrides（手入力）があればそれ、無ければ最低返済見積で、
  amount_source に manual / estimate を記録する（リボ請求額などのアプリ側計算は近似）。
- 一次ストアが端末ローカルの項目（サブスク等の支払予定）はサーバーに無いため含めない。
  その旨は warnings に明記する。

環境変数:
  SUPABASE_URL                プロジェクト URL（例: https://<ref>.supabase.co）
  SUPABASE_SERVICE_ROLE_KEY   service role キー（読み取りにのみ使用）
  ASSET_SNAPSHOT_USER_ID      対象ユーザーの auth uuid（全クエリで固定条件にする）

使い方:
  python3 scripts/asset_snapshot_export.py --output-dir <dir>
  → <dir>/latest.json と <dir>/history/YYYY-MM-DD-HHmm.json を書く（履歴は直近40件に剪定）。
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import sys
import urllib.parse
import urllib.request
from datetime import date, datetime, timedelta, timezone

JST = timezone(timedelta(hours=9))
SALARY_DAY = 25  # 給料日サイクル（25日〜翌月24日）。ページの支払表と同じ前提。

# 組み込み固定費（アプリの _builtInRecurringFixedCosts と同一定数）。
# 支払済みの判定材料がサーバーに無いため、到来前分だけを今後の支払いとして出す。
BUILTIN_FIXED_COSTS = [
    {"name": "KDDI", "amount": 5764, "day": 25, "cadence": "monthly"},
    {"name": "家賃", "amount": 63000, "day": 25, "cadence": "monthly"},
    {"name": "水道代", "amount": 2400, "day": 22, "cadence": "bimonthly_even"},
    {"name": "ガス代", "amount": 4500, "day": 12, "cadence": "monthly"},
]


def round_yen(value: float) -> int:
    """Dart の round() と同じく 0.5 は絶対値方向へ丸める。"""
    if value >= 0:
        return int(math.floor(value + 0.5))
    return int(math.ceil(value - 0.5))


def normalize(name: str) -> str:
    return re.sub(r"\s+", "", (name or "").lower()).replace("　", "")


def contains_any(key: str, keywords) -> bool:
    return any(k in key for k in keywords)


def contains_all(key: str, keywords) -> bool:
    return all(k in key for k in keywords)


def account_id_for_name(name: str) -> str:
    """アプリの _accountIdForName の移植（月次状態ペイロードのキー照合に使う）。"""
    key = normalize(name)
    if contains_all(key, ["アコム", "ショッピング"]):
        return "acom_shopping"
    if contains_all(key, ["アコム", "ローン"]):
        return "acom_card_loan"
    if contains_any(key, ["モビット", "mobit"]):
        return "mobit"
    if contains_any(key, ["じぶん", "jibun"]):
        if contains_any(key, ["ローン", "loan"]):
            return "jibun_bank_card_loan"
        return "jibun_bank"
    if (
        contains_any(key, ["smbcカードローン", "smbccardloan", "smbccl"])
        or contains_all(key, ["三井住友", "cl"])
        or contains_all(key, ["三井住友", "カードローン"])
    ):
        return "smbc_card_loan"
    if contains_any(key, ["横浜銀行"]):
        return "yokohama_bank"
    if contains_any(key, ["aupay"]):
        return "aupay_card"
    if contains_any(key, ["paypay"]):
        return "paypay_card"
    if contains_any(key, ["ファミペイ", "famipay"]):
        return "famipay_card"
    if contains_any(key, ["kddi"]):
        return "kddi_provider"
    if key == "rent" or contains_any(key, ["家賃"]):
        return "rent"
    if contains_any(key, ["水道", "すいどう", "water"]):
        return "water_bill"
    if contains_any(key, ["ガス", "gas"]):
        return "gas_bill"
    if key == "au" or contains_any(key, ["通信", "携帯"]):
        return "au"
    if contains_any(key, ["三菱ufjeスマート証券", "eスマート証券"]):
        return "mufg_esmart_securities"
    if contains_any(key, ["財布", "wallet"]):
        return "wallet_cash"
    if contains_all(key, ["三井住友", "大塚"]):
        return "smbc_otsuka_branch"
    if contains_all(key, ["三井住友", "神田"]):
        return "smbc_kanda_branch"
    slug = re.sub(r"[^a-z0-9]+", "_", key).strip("_")
    return slug or "unknown_account"


def classify_liability(name: str, balance: float) -> dict:
    """アプリの _classifyAccount（負債側）の移植。

    戻り値: payment_day（None 可）, annual_rate, minimum_payment_rate,
    minimum_payment_floor, full_payment_estimate, included_in_card（au のみ True）。
    """
    key = normalize(name)
    principal = abs(balance)

    def liability(day, rate, min_rate, floor, full=False, included=False):
        return {
            "payment_day": day,
            "annual_rate": rate,
            "minimum_payment_rate": min_rate,
            "minimum_payment_floor": floor,
            "full_payment_estimate": full,
            "included_in_card": included,
        }

    def consumer_finance(day, rate=0.15):
        return liability(day, rate, 0.04, 4000)

    def bank_loan(day):
        return liability(day, 0.145, 0.03, 3000)

    def credit_card(day):
        return liability(day, 0.15, 0.03, 3000)

    if contains_all(key, ["アコム", "ショッピング"]):
        return liability(26, 0.146, 0.03, 3000)
    if contains_all(key, ["アコム", "ローン"]):
        return consumer_finance(8)
    if contains_any(key, ["モビット", "mobit"]):
        return consumer_finance(15)
    if contains_any(key, ["じぶん", "jibun"]):
        return bank_loan(27)
    account_id = account_id_for_name(name)
    if account_id == "smbc_card_loan":
        return bank_loan(15)
    if contains_all(key, ["三井住友", "cl"]):
        return bank_loan(15)
    if contains_any(key, ["横浜銀行"]):
        return bank_loan(15)
    if contains_any(key, ["aupay", "aupayカード"]):
        return credit_card(10)
    if contains_any(key, ["paypay"]):
        return credit_card(27)
    if contains_any(key, ["ファミペイ", "famipay"]):
        return credit_card(27)
    if account_id in ("kddi_provider", "rent", "water_bill", "gas_bill"):
        day = {"kddi_provider": 25, "rent": 25, "water_bill": 22, "gas_bill": 12}[account_id]
        return liability(day, 0, 1, principal, full=True)
    if contains_any(key, ["機器代金"]) and contains_any(key, ["au", "kddi"]):
        # au/KDDI の機器代金 (分割) は単独の引き落としではなく au の請求に
        # 含まれ、auPayカード請求へ内包される。独立した予定額は出さない
        # (アプリ側の分類と同一)。
        return liability(25, 0, 0, 0, full=False, included=True)
    if key == "au" or contains_any(key, ["通信", "携帯"]):
        # KDDI/au の口座振替日は毎月25日。旧移植値 11 はアプリ側で
        # 2026-12-06 に 25 へ是正されたが本移植へ未反映だった。
        return liability(25, 0, 1, principal, full=True, included=True)
    if contains_any(key, ["カード", "card", "クレカ"]):
        return credit_card(None)
    if contains_any(key, ["ローン", "loan", "銀行"]):
        return bank_loan(None)
    return liability(None, 0.12, 0.03, 3000)


BORROWING_IDS_PREFIX = ()  # 種別判定は分類結果ではなくアプリの kind 基準のため下記集合で代用
BORROWING_ACCOUNT_IDS = {
    "acom_shopping", "acom_card_loan", "mobit", "jibun_bank_card_loan",
    "smbc_card_loan", "yokohama_bank", "aupay_card", "paypay_card", "famipay_card",
}


def is_borrowing(name: str, classification: dict) -> bool:
    """アプリの isBorrowing（cardLoan/shoppingDebt/creditCard）の近似。

    分類表で年率>0 かつ full_payment_estimate でない負債を借入系とみなす。
    """
    if classification["full_payment_estimate"]:
        return False
    return classification["annual_rate"] > 0


class SupabaseReader:
    def __init__(self, base_url: str, service_key: str, user_id: str):
        self.base = base_url.rstrip("/") + "/rest/v1"
        self.key = service_key
        self.user_id = user_id

    def get(self, table: str, params: dict) -> list:
        query = urllib.parse.urlencode(params, safe=",.:()")
        url = f"{self.base}/{table}?{query}"
        req = urllib.request.Request(
            url,
            headers={
                "apikey": self.key,
                "Authorization": f"Bearer {self.key}",
                "Accept": "application/json",
            },
        )
        with urllib.request.urlopen(req, timeout=60) as res:
            return json.loads(res.read().decode("utf-8"))


def month_key(d: date) -> str:
    return f"{d.year:04d}-{d.month:02d}"


def add_months(d: date, n: int) -> date:
    month = d.month - 1 + n
    year = d.year + month // 12
    month = month % 12 + 1
    day = min(d.day, [31, 29 if year % 4 == 0 and (year % 100 != 0 or year % 400 == 0) else 28,
                      31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1])
    return date(year, month, day)


def clamp_day(year: int, month: int, day: int) -> date:
    last = [31, 29 if year % 4 == 0 and (year % 100 != 0 or year % 400 == 0) else 28,
            31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
    return date(year, month, min(day, last))


def cycle_bounds(today: date):
    """給料日サイクル（25日〜翌月24日）の開始・終了日を返す。"""
    if today.day >= SALARY_DAY:
        start = date(today.year, today.month, SALARY_DAY)
    else:
        prev = add_months(date(today.year, today.month, 1), -1)
        start = date(prev.year, prev.month, SALARY_DAY)
    end = add_months(start, 1) - timedelta(days=1)
    return start, end


# 内閣府の祝日一覧 (アプリの AssetSpendingAttentionCalendar.holidays と同一表。
# 振替休日・国民の休日を含む)。対象は 2026/2027 年のみで、それ以外の年は
# 土日だけで営業日判定する (アプリ側と同じ制約)。
JAPANESE_HOLIDAYS = {
    date(2026, 1, 1), date(2026, 1, 12), date(2026, 2, 11), date(2026, 2, 23),
    date(2026, 3, 20), date(2026, 4, 29), date(2026, 5, 3), date(2026, 5, 4),
    date(2026, 5, 5), date(2026, 5, 6), date(2026, 7, 20), date(2026, 8, 11),
    date(2026, 9, 21), date(2026, 9, 22), date(2026, 9, 23), date(2026, 10, 12),
    date(2026, 11, 3), date(2026, 11, 23),
    date(2027, 1, 1), date(2027, 1, 11), date(2027, 2, 11), date(2027, 2, 23),
    date(2027, 3, 21), date(2027, 3, 22), date(2027, 4, 29), date(2027, 5, 3),
    date(2027, 5, 4), date(2027, 5, 5), date(2027, 7, 19), date(2027, 8, 11),
    date(2027, 9, 20), date(2027, 9, 23), date(2027, 10, 11), date(2027, 11, 3),
    date(2027, 11, 23),
}


def adjust_to_business_day(d: date) -> date:
    """口座振替は支払日が金融機関の休業日 (土日・祝日) なら翌営業日に
    引き落とされるため、休業日でなくなるまで翌日へ寄せる (アプリ側の
    _adjustToBusinessDay と同一)。"""
    while d.weekday() >= 5 or d in JAPANESE_HOLIDAYS:
        d += timedelta(days=1)
    return d


def cycle_payment_date(cycle_start: date, payment_day: int) -> date:
    """サイクル内での支払日。25日以降は開始月、それ以外は翌月。
    算出後に翌営業日への繰り延べを適用する。"""
    if payment_day >= SALARY_DAY:
        resolved = clamp_day(cycle_start.year, cycle_start.month, payment_day)
    else:
        nxt = add_months(cycle_start, 1)
        resolved = clamp_day(nxt.year, nxt.month, payment_day)
    return adjust_to_business_day(resolved)


def lookup(mapping, account_id: str, name: str):
    """ペイロードのマップは口座ID・口座名のどちらでもキーになり得る（アプリ実装に合わせ両方見る）。"""
    if not isinstance(mapping, dict):
        return None
    if account_id in mapping:
        return mapping[account_id]
    trimmed = (name or "").strip()
    if trimmed in mapping:
        return mapping[trimmed]
    if name in mapping:
        return mapping[name]
    return None


def as_float(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output-dir", required=True)
    args = parser.parse_args()

    supabase_url = os.environ.get("SUPABASE_URL", "")
    service_key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "")
    user_id = os.environ.get("ASSET_SNAPSHOT_USER_ID", "")
    missing = [n for n, v in [
        ("SUPABASE_URL", supabase_url),
        ("SUPABASE_SERVICE_ROLE_KEY", service_key),
        ("ASSET_SNAPSHOT_USER_ID", user_id),
    ] if not v]
    if missing:
        print(f"ERROR: required environment variables are not set: {', '.join(missing)}",
              file=sys.stderr)
        return 1

    reader = SupabaseReader(supabase_url, service_key, user_id)
    now = datetime.now(JST)
    today = now.date()
    cycle_start, cycle_end = cycle_bounds(today)
    cycle_months = sorted({month_key(cycle_start), month_key(cycle_end)})

    # --- 残高（cfo_assets の口座ごと最新行） ---
    rows = reader.get("cfo_assets", {
        "select": "id,user_id,title,amount,created_at",
        "user_id": f"eq.{user_id}",
        "order": "created_at.desc,id.desc",
        "limit": "5000",
    })
    for row in rows:
        if row.get("user_id") != user_id:
            print("ERROR: cfo_assets returned a row for a different user_id", file=sys.stderr)
            return 1
    latest: dict[str, dict] = {}
    for row in rows:
        title = row.get("title") or ""
        if title and title not in latest:
            latest[title] = row
    if not latest:
        print("ERROR: no cfo_assets rows found for the configured user_id", file=sys.stderr)
        return 1

    accounts = []
    total_assets = 0.0
    total_liabilities = 0.0
    data_as_of = None
    for title, row in latest.items():
        amount = float(row["amount"])
        if amount > 0:
            total_assets += amount
        elif amount < 0:
            total_liabilities += amount
        updated = row.get("created_at")
        if updated and (data_as_of is None or updated > data_as_of):
            data_as_of = updated
        accounts.append({
            "id": account_id_for_name(title),
            "name": title,
            "balance": round_yen(amount),
            "updated_at": updated,
            "kind": "asset" if amount >= 0 else "liability",
        })
    accounts.sort(key=lambda a: -abs(a["balance"]))

    # --- 月次状態（支払予定・支払済み等） ---
    states = reader.get("asset_liability_monthly_states", {
        "select": "month_key,payload,updated_at",
        "user_id": f"eq.{user_id}",
        "month_key": f"in.({','.join(cycle_months)})",
    })
    payload: dict = {}
    state_updated_at = None
    for state in sorted(states, key=lambda s: s.get("month_key") or ""):
        p = state.get("payload") or {}
        for key_name, value in p.items():
            if isinstance(value, dict) and isinstance(payload.get(key_name), dict):
                merged = dict(payload[key_name])
                merged.update(value)
                payload[key_name] = merged
            else:
                payload[key_name] = value
        if state.get("updated_at") and (state_updated_at is None or state["updated_at"] > state_updated_at):
            state_updated_at = state["updated_at"]

    settings_rows = reader.get("asset_liability_payment_source_settings", {
        "select": "payload",
        "user_id": f"eq.{user_id}",
        "month_key": "eq.global",
    })
    global_settings = (settings_rows[0].get("payload") if settings_rows else {}) or {}

    payment_overrides = payload.get("payment_overrides") or {}
    actual_amounts = payload.get("actual_payment_amounts") or {}
    paid_ids = payload.get("paid_account_ids") or []
    confirmed_days = payload.get("confirmed_payment_days") or {}
    rate_overrides = payload.get("annual_rate_overrides") or {}
    source_ids = payload.get("payment_source_account_ids") or {}
    default_source_ids = global_settings.get("payment_source_account_ids") or {}
    names_by_id = {a["id"]: a["name"] for a in accounts}

    def is_paid(account_id: str, name: str) -> bool:
        return account_id in paid_ids or (name or "").strip() in paid_ids or name in paid_ids

    def payment_source_name(account_id: str, name: str):
        source_id = lookup(source_ids, account_id, name)
        if source_id is None:
            source_id = lookup(default_source_ids, account_id, name)
        if not source_id or source_id == account_id:
            return None
        return names_by_id.get(source_id)

    # --- 負債明細 ---
    debts = []
    upcoming = []
    overdue = []
    for account in accounts:
        if account["balance"] >= 0:
            continue
        name = account["name"]
        account_id = account["id"]
        principal = abs(float(account["balance"]))
        cls = classify_liability(name, account["balance"])
        rate = as_float(lookup(rate_overrides, account_id, name))
        if rate is None:
            rate = cls["annual_rate"]
        interest = principal * rate / 12.0
        if not is_borrowing(name, cls) and cls["full_payment_estimate"]:
            minimum_payment = principal + interest
        else:
            minimum_payment = min(
                principal + interest,
                max(cls["minimum_payment_floor"], principal * cls["minimum_payment_rate"]),
            )
        manual = as_float(lookup(payment_overrides, account_id, name))
        if manual is not None:
            scheduled = manual
            amount_source = "manual"
        else:
            scheduled = minimum_payment
            amount_source = "estimate"
        actual = as_float(lookup(actual_amounts, account_id, name))
        paid = is_paid(account_id, name)

        confirmed_day = as_float(lookup(confirmed_days, account_id, name))
        payment_day = cls["payment_day"]
        if confirmed_day is not None and 1 <= confirmed_day <= 31 and confirmed_day == int(confirmed_day):
            payment_day = int(confirmed_day)
        due = cycle_payment_date(cycle_start, payment_day) if payment_day else None
        is_overdue = bool(due and due < today and not paid and scheduled > 0)
        if due and due >= today:
            next_debit = due
        elif due:
            next_cycle_start = add_months(cycle_start, 1)
            next_debit = cycle_payment_date(next_cycle_start, payment_day) if payment_day else None
        else:
            next_debit = None

        debt = {
            "id": account_id,
            "name": name,
            "balance": account["balance"],
            "next_debit_date": next_debit.isoformat() if next_debit else None,
            "due_date_in_cycle": due.isoformat() if due else None,
            "next_debit_amount": round_yen(actual if (paid and actual is not None) else scheduled),
            "amount_source": amount_source if not (paid and actual is not None) else "actual",
            "paid_this_cycle": paid,
            "payment_source": payment_source_name(account_id, name),
            "included_in_card": cls["included_in_card"],
        }
        debts.append(debt)
        if is_overdue:
            overdue.append({
                "name": name,
                "due_date": due.isoformat(),
                "amount": round_yen(scheduled),
                "amount_source": amount_source,
            })
        elif due and not paid and scheduled > 0 and not cls["included_in_card"]:
            upcoming.append({
                "date": due.isoformat(),
                "name": name,
                "amount": round_yen(scheduled),
                "amount_source": amount_source,
                "paid": False,
                "source": "debt",
            })

    # --- 組み込み固定費（到来分のみ。支払済み判定はサーバーに無い） ---
    for cost in BUILTIN_FIXED_COSTS:
        due = cycle_payment_date(cycle_start, cost["day"])
        if cost["cadence"] == "bimonthly_even" and due.month % 2 != 0:
            continue
        if due >= today:
            upcoming.append({
                "date": due.isoformat(),
                "name": cost["name"],
                "amount": cost["amount"],
                "amount_source": "builtin",
                "paid": False,
                "source": "builtin_fixed_cost",
            })

    upcoming.sort(key=lambda u: (u["date"], u["name"]))

    # --- 入金予定 ---
    income_rows = reader.get("asset_liability_income_plans", {
        "select": "month_key,payload",
        "user_id": f"eq.{user_id}",
        "month_key": f"in.({','.join(cycle_months)})",
    })
    income = []
    for row in income_rows:
        for plan in (row.get("payload") or {}).get("income_plans") or []:
            plan_date = plan.get("date")
            income.append({
                "date": plan_date,
                "name": plan.get("name"),
                "amount": round_yen(as_float(plan.get("amount")) or 0),
                "received": bool(plan.get("received")),
            })
    income.sort(key=lambda i: i["date"] or "")

    warnings = [
        "サブスク等の定期支払い（アプリ側でのみ管理されている項目）はこのスナップショットに含まれません。",
    ]
    stale_count = 0
    for account in accounts:
        updated = account.get("updated_at")
        if updated:
            try:
                observed = datetime.fromisoformat(updated.replace("Z", "+00:00"))
                if (now - observed.astimezone(JST)).days >= 30:
                    stale_count += 1
            except ValueError:
                pass
    if stale_count:
        warnings.append(f"最終更新から30日以上経過した口座が {stale_count} 件あります。")
    if state_updated_at:
        warnings.append(f"支払状態データの最終同期: {state_updated_at}")

    snapshot = {
        "generated_at": now.isoformat(),
        "data_as_of": data_as_of,
        "cycle": {"start": cycle_start.isoformat(), "end": cycle_end.isoformat()},
        "totals": {
            "total_assets": round_yen(total_assets),
            "total_liabilities": round_yen(total_liabilities),
            "net_worth": round_yen(total_assets + total_liabilities),
        },
        "accounts": accounts,
        "debts": debts,
        "upcoming_payments": upcoming,
        "overdue": overdue,
        "income": income,
        "warnings": warnings,
    }

    output_dir = args.output_dir
    history_dir = os.path.join(output_dir, "history")
    os.makedirs(history_dir, exist_ok=True)
    text = json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n"
    with open(os.path.join(output_dir, "latest.json"), "w", encoding="utf-8") as f:
        f.write(text)
    history_name = now.strftime("%Y-%m-%d-%H%M") + ".json"
    with open(os.path.join(history_dir, history_name), "w", encoding="utf-8") as f:
        f.write(text)
    history_files = sorted(os.listdir(history_dir))
    for old in history_files[:-40]:
        os.remove(os.path.join(history_dir, old))

    # 公開リポジトリの Actions ログに残るため、金額は出力せず件数のみ出す。
    print(f"snapshot written: accounts={len(accounts)} debts={len(debts)} "
          f"overdue={len(overdue)} upcoming={len(upcoming)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
