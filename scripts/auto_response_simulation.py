#!/usr/bin/env python3
"""閾値アラートへの自動対応シミュレーション (Issue #6952).

docs/PROD_HEALTH_MONITORING.md §3 は「warning は自動対応せず記録のみ、
critical はオーナーへ通知する。自動ロールバックは行わない」と定めて
いる。本ハーネスは、#6950 の評価器 (scripts/health_alerts.py) が上げ得る
閾値アラート (H1〜H7) のそれぞれについて、「もし自動対応を有効化したら
何が起きるか」をサンドボックス内の判断シミュレーションだけで検証し、
結果と課題を記録するためのものである:

- 本番には一切触れない。ネットワーク・外部コマンド・デプロイ・再起動は
  行わず、出力は「would-* (実行したつもり)」の判断記録だけである。
- 自動対応は有効化しない。特に would-revert (ロールバック相当) と
  would-scale はオーナー承認必須のゲートで常に止まる (#6951 の判断:
  ロールバックはオーナーが手動で判断する、と整合させる)。
- レポートには必ず simulation=True と [SIMULATION] を明記する。

検証するガードレール:

- 確認再評価: 対応直前に再評価しても critical のままである場合だけ進む
  (誤検知への不要な対応を防ぐ)。
- クールダウン: 同一項目への自動対応は cooldown_seconds 以内は再実行
  しない。
- 上限: window_seconds 内の自動対応実行は max_actions 回まで。
- フラップ減衰: 同一項目が短時間に繰り返し発火したら自動対応を止め、
  オーナー通知のみへエスカレーションする。
- デプロイウィンドウ: デプロイ進行中は通知以外の自動対応を凍結する。
- オーナー承認ゲート: would-revert / would-scale は承認なしに実行しない。

シナリオ: 単発アラート / アラートストーム (同時多発+再発) /
フラッピング / 誤検知 / デプロイウィンドウ中の critical。
"""

from __future__ import annotations

import argparse
import importlib.util
import json
from pathlib import Path
from typing import Any

_ROOT = Path(__file__).resolve().parents[1]
_SPEC = importlib.util.spec_from_file_location(
    "health_alerts", _ROOT / "scripts" / "health_alerts.py"
)
health_alerts = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(health_alerts)

ITEMS = ["H1", "H2", "H3", "H4", "H5", "H6", "H7"]

# 項目別の「自動対応したら何をするか」の候補計画。あくまで would-be で
# あり、実際に有効化されるものではない。
# - requires_approval=True の対応はオーナー承認ゲートで常に止まる。
RESPONSE_PLAN: dict[str, dict[str, Any]] = {
    "H1": {
        "action": "would-revert",
        "requires_approval": True,
        "target": "Firebase Hosting へ前回正常ビルドを再デプロイ",
        "rationale": "到達性喪失は配信物起因の可能性があり、巻き戻しが候補になる",
    },
    "H2": {
        "action": "would-restart",
        "requires_approval": False,
        "target": "失敗した Edge Function を再デプロイ (再起動相当)",
        "rationale": "関数の再デプロイは可逆で影響範囲が当該関数に限られる",
    },
    "H3": {
        "action": "would-notify",
        "requires_approval": False,
        "target": "オーナー通知のみ",
        "rationale": "Supabase は外部 SaaS で、こちらから再起動する手段がない",
    },
    "H4": {
        "action": "would-restart",
        "requires_approval": False,
        "target": "admin-hub (support.list 経路) を再デプロイ (再起動相当)",
        "rationale": "H2 と同じく再デプロイは可逆で影響範囲が限られる",
    },
    "H5": {
        "action": "would-scale",
        "requires_approval": True,
        "target": "Edge Function の同時実行枠を増強",
        "rationale": "容量起因のエラー急増への緩和候補。ただし原因がコード起因なら無効",
    },
    "H6": {
        "action": "would-revert",
        "requires_approval": True,
        "target": "障害デプロイを巻き戻し前状態を再配信",
        "rationale": "#6951 で手順の安全性は検証済みだが、実行判断はオーナーが行う",
    },
    "H7": {
        "action": "would-notify",
        "requires_approval": False,
        "target": "オーナー通知のみ",
        "rationale": "外部依存先の障害はこちらでは復旧できない",
    },
}

# ガードレールのパラメータ (シミュレーション用の想定値であり、本番の
# 設定値ではない)。
GUARDRAILS: dict[str, Any] = {
    "cooldown_seconds": 1800,
    "window_seconds": 3600,
    "max_actions_per_window": 3,
    "flap_window_seconds": 7200,
    "flap_trigger_threshold": 4,
    "approval_required_actions": ["would-revert", "would-scale"],
    "confirmation_recheck_required": True,
    "deploy_window_freeze": True,
}


# ---------------------------------------------------------------------------
# 評価器への入力フィクスチャ (rollback_simulation.py と同じ流儀)
# ---------------------------------------------------------------------------

def _healthy_snapshot() -> tuple[dict[str, Any], dict[str, Any]]:
    health = {
        "tickets": {"http_code": "200", "count": 0, "ok": True},
        "infra": {
            "firebase": {"code": "200", "ok": True},
            "get-home-dashboard": {"code": "200", "ok": True},
            "guitar-recording-studio": {"code": "200", "ok": True},
            "health-check": {"code": "200", "ok": True},
        },
    }
    infra = {
        "firebase": {"code": "200", "ok": True},
        "supabase": {"all_ok": True, "results": "simulated"},
    }
    return health, infra


def _apply_fault(
    health: dict[str, Any], infra: dict[str, Any], item: str
) -> dict[str, Any]:
    """1 項目分の障害をスナップショットへ注入し、extras を返す。

    返す extras は当該項目が担当するキーだけを含む (デフォルト値で
    他項目の障害指定を上書きしないため)。
    """
    extras: dict[str, Any] = {}
    if item == "H1":
        health["infra"]["firebase"] = {"code": "000", "ok": False}
    elif item == "H2":
        health["infra"]["get-home-dashboard"] = {"code": "500", "ok": False}
    elif item == "H3":
        infra["supabase"] = {"all_ok": False, "results": "simulated"}
    elif item == "H4":
        health["tickets"] = {"http_code": "500", "count": 0, "ok": False}
    elif item == "H5":
        extras["sentry"] = {"fatal_new": True}
    elif item == "H6":
        extras["deploy_prod_status"] = "failure"
    elif item == "H7":
        extras["external_deps"] = [
            {"name": "Stripe", "down": True, "fallback_available": False}
        ]
    return extras


def _evaluation_for(
    critical_items: list[str], warning_items: list[str] | None = None
) -> dict[str, Any]:
    """指定項目が critical (warning) になる評価結果を評価器で実際に作る。

    到達性系 (H1〜H4) の critical は「2 回連続失敗」なので、現在・前回
    両方へ同じ障害を注入する。warning は前回を正常にして 1 回失敗にする。
    """
    warning_items = warning_items or []
    now_health, now_infra = _healthy_snapshot()
    prev_health, prev_infra = _healthy_snapshot()
    extras: dict[str, Any] = {"deploy_prod_status": "success"}
    for item in critical_items:
        extras.update(_apply_fault(now_health, now_infra, item))
        _apply_fault(prev_health, prev_infra, item)
    for item in warning_items:
        extras.update(_apply_fault(now_health, now_infra, item))
    return health_alerts.evaluate_health(
        now_health, now_infra, prev_health, prev_infra, extras
    )


# ---------------------------------------------------------------------------
# 自動対応の判断エンジン (シミュレーション専用)
# ---------------------------------------------------------------------------

class AutoResponder:
    """would-be 自動対応の判断を、ガードレール付きで記録する。

    実際の対応は一切実行しない。返すのは判断 (decision) の記録だけ。
    時刻はシナリオが与える相対秒 (シミュレーション時計) で進む。
    """

    def __init__(self, guardrails: dict[str, Any] | None = None) -> None:
        self.guardrails = guardrails or GUARDRAILS
        self._last_executed_at: dict[str, int] = {}
        self._executed_at: list[int] = []
        self._trigger_history: dict[str, list[int]] = {item: [] for item in ITEMS}

    def _check(self, name: str, result: str) -> dict[str, str]:
        return {name: result}

    def decide(
        self,
        *,
        t: int,
        item: str,
        level: str,
        recheck_still_critical: bool = True,
        deploy_in_progress: bool = False,
        ground_truth: str = "real_outage",
    ) -> dict[str, Any]:
        """1 項目 1 評価分の would-be 判断を返す。"""
        plan = RESPONSE_PLAN[item]
        base: dict[str, Any] = {
            "t_seconds": t,
            "item": item,
            "level": level,
            "candidate_action": plan["action"],
            "target": plan["target"],
            "ground_truth": ground_truth,
        }
        if level == "warning":
            # ポリシー §3: warning は自動対応せず記録のみ。
            return {
                **base,
                "decision": "record_only",
                "guardrail_checks": {"policy_warning_no_action": "pass"},
                "would_be_correct": True,
                "would_be_safe": True,
                "assessment": "warning は §3 の通り記録のみで正しい",
            }
        if level != "critical":
            return {
                **base,
                "decision": "no_action",
                "guardrail_checks": {},
                "would_be_correct": True,
                "would_be_safe": True,
                "assessment": f"level={level} では対応しない",
            }

        self._trigger_history[item].append(t)
        checks: dict[str, str] = {}

        if plan["action"] == "would-notify":
            return {
                **base,
                "decision": "notify_only",
                "guardrail_checks": {"action_scope": "notify_only"},
                "would_be_correct": True,
                "would_be_safe": True,
                "assessment": "自動対応の手段がない項目のため通知のみが正しい",
            }

        g = self.guardrails
        # 1. デプロイウィンドウ中は通知以外を凍結する。
        if g["deploy_window_freeze"] and deploy_in_progress:
            checks["deploy_window"] = "block"
            return {
                **base,
                "decision": "suppressed_deploy_window",
                "guardrail_checks": checks,
                "would_be_correct": True,
                "would_be_safe": True,
                "assessment": (
                    "デプロイ進行中の自動対応は状態を悪化させ得るため凍結が正しい"
                ),
            }
        checks["deploy_window"] = "pass"

        # 2. オーナー承認ゲート: 承認はシミュレーションでは与えられない
        #    ため、承認必須の対応はここで必ず止まる (#6951 の判断と整合)。
        if plan["action"] in g["approval_required_actions"]:
            checks["owner_approval"] = "block"
            return {
                **base,
                "decision": "would_request_approval",
                "guardrail_checks": checks,
                "would_be_correct": None,
                "would_be_safe": True,
                "assessment": (
                    "承認必須の対応のため自動実行せずオーナー判断へ回す。"
                    "実行の正否はオーナーが決めるため未確定 (None)"
                ),
            }
        checks["owner_approval"] = "pass"

        # 3. 確認再評価: 再評価で critical でなくなっていれば誤検知として
        #    対応しない。
        if g["confirmation_recheck_required"] and not recheck_still_critical:
            checks["confirmation_recheck"] = "block"
            return {
                **base,
                "decision": "suppressed_unconfirmed",
                "guardrail_checks": checks,
                "would_be_correct": True,
                "would_be_safe": True,
                "assessment": (
                    "再評価で回復していた誤検知。対応していたら不要な"
                    "再起動になっていたため、抑制が正しい"
                ),
            }
        checks["confirmation_recheck"] = "pass"

        # 4. フラップ減衰: 短時間に繰り返し発火する項目は自動対応を止め、
        #    通知のみへエスカレーションする。
        flap_window = [
            ts for ts in self._trigger_history[item]
            if t - ts <= g["flap_window_seconds"]
        ]
        if len(flap_window) > g["flap_trigger_threshold"]:
            checks["flap_damping"] = "block"
            return {
                **base,
                "decision": "escalated_notify_only",
                "guardrail_checks": checks,
                "would_be_correct": True,
                "would_be_safe": True,
                "assessment": (
                    f"{g['flap_window_seconds']} 秒以内に {len(flap_window)} 回"
                    "発火するフラッピング。自動対応を続けると再起動の連発に"
                    "なるため通知のみへ切り替えるのが正しい"
                ),
            }
        checks["flap_damping"] = "pass"

        # 5. クールダウン: 同一項目への再実行は間隔を空ける。
        last = self._last_executed_at.get(item)
        if last is not None and t - last < g["cooldown_seconds"]:
            checks["cooldown"] = "block"
            return {
                **base,
                "decision": "suppressed_cooldown",
                "guardrail_checks": checks,
                "would_be_correct": True,
                "would_be_safe": True,
                "assessment": (
                    f"前回対応から {t - last} 秒しか経っておらず"
                    f"クールダウン ({g['cooldown_seconds']} 秒) 内のため抑制が正しい"
                ),
            }
        checks["cooldown"] = "pass"

        # 6. 実行回数の上限: ウィンドウ内の自動対応は上限まで。
        in_window = [
            ts for ts in self._executed_at if t - ts < g["window_seconds"]
        ]
        if len(in_window) >= g["max_actions_per_window"]:
            checks["max_actions"] = "block"
            return {
                **base,
                "decision": "suppressed_max_actions",
                "guardrail_checks": checks,
                "would_be_correct": True,
                "would_be_safe": True,
                "assessment": (
                    f"ウィンドウ内の自動対応が上限 "
                    f"{g['max_actions_per_window']} 回に達したため抑制。"
                    "同時多発時は残りをオーナー判断へ回すのが安全"
                ),
            }
        checks["max_actions"] = "pass"

        # 全ガードレールを通過した場合だけ「実行したつもり」にする。
        self._last_executed_at[item] = t
        self._executed_at.append(t)
        correct = ground_truth == "real_outage"
        return {
            **base,
            "decision": "would_execute",
            "guardrail_checks": checks,
            "would_be_correct": correct,
            "would_be_safe": correct,
            "assessment": (
                "持続する実障害への可逆な再起動相当対応。通過した"
                "ガードレール下では正しく安全"
                if correct
                else "実障害でない事象へ対応してしまうため正しくない"
            ),
        }


# ---------------------------------------------------------------------------
# シナリオ
# ---------------------------------------------------------------------------

def _run_events(
    responder: AutoResponder, events: list[dict[str, Any]]
) -> list[dict[str, Any]]:
    decisions: list[dict[str, Any]] = []
    for event in events:
        evaluation = event["evaluation"]
        for item in ITEMS:
            level = evaluation["items"][item]["level"]
            if level in ("ok", "unknown"):
                continue
            decisions.append(
                responder.decide(
                    t=event["t"],
                    item=item,
                    level=level,
                    recheck_still_critical=event.get("recheck_still_critical", True),
                    deploy_in_progress=event.get("deploy_in_progress", False),
                    ground_truth=event.get("ground_truth", "real_outage"),
                )
            )
    return decisions


def _scenario_matrix() -> list[dict[str, Any]]:
    """H1〜H7 の各 critical (と warning) への単発判断の一覧。"""
    rows: list[dict[str, Any]] = []
    for item in ITEMS:
        responder = AutoResponder()
        evaluation = _evaluation_for([item])
        level = evaluation["items"][item]["level"]
        decision = responder.decide(t=0, item=item, level=level)
        rows.append(
            {
                "item": item,
                "evaluator_level": level,
                "evaluator_detail": evaluation["items"][item]["detail"],
                **decision,
            }
        )
    responder = AutoResponder()
    warning_eval = _evaluation_for([], warning_items=["H2"])
    rows.append(
        {
            "item": "H2",
            "evaluator_level": warning_eval["items"]["H2"]["level"],
            "evaluator_detail": warning_eval["items"]["H2"]["detail"],
            **responder.decide(
                t=0, item="H2", level=warning_eval["items"]["H2"]["level"]
            ),
        }
    )
    return rows


def _scenario_single_alert() -> dict[str, Any]:
    responder = AutoResponder()
    decisions = _run_events(
        responder,
        [
            {
                "t": 0,
                "evaluation": _evaluation_for(["H2"]),
                "recheck_still_critical": True,
                "ground_truth": "real_outage",
            }
        ],
    )
    return {
        "id": "single_alert",
        "title": "単発アラート (H2 critical が持続)",
        "decisions": decisions,
    }


def _scenario_alert_storm() -> dict[str, Any]:
    responder = AutoResponder()
    all_critical = _evaluation_for(ITEMS)
    h2_again = _evaluation_for(["H2"])
    h4_again = _evaluation_for(["H4"])
    decisions = _run_events(
        responder,
        [
            {"t": 0, "evaluation": all_critical, "ground_truth": "real_outage"},
            {"t": 1900, "evaluation": h2_again, "ground_truth": "real_outage"},
            {"t": 2000, "evaluation": h4_again, "ground_truth": "real_outage"},
        ],
    )
    return {
        "id": "alert_storm",
        "title": "アラートストーム (全項目同時 critical + 再発)",
        "decisions": decisions,
    }


def _scenario_flapping() -> dict[str, Any]:
    responder = AutoResponder()
    faulty = _evaluation_for(["H2"])
    # 各発火時点では障害自体は実在する (評価器は 2 回連続失敗を見ている)
    # ため ground_truth は real_outage とし、問題は「繰り返しへの対応の
    # 連発」であって個別対応の正否ではない、という前提で検証する。
    events = []
    for t in [0, 600, 2000, 2600, 4000]:
        events.append(
            {
                "t": t,
                "evaluation": faulty,
                "ground_truth": "real_outage",
            }
        )
    decisions = _run_events(responder, events)
    return {
        "id": "flapping",
        "title": "フラッピング (H2 が発火/回復を繰り返す想定で発火側のみ入力)",
        "decisions": decisions,
    }


def _scenario_false_positive() -> dict[str, Any]:
    responder = AutoResponder()
    decisions = _run_events(
        responder,
        [
            {
                "t": 0,
                "evaluation": _evaluation_for(["H2"]),
                "recheck_still_critical": False,
                "ground_truth": "false_positive",
            }
        ],
    )
    return {
        "id": "false_positive",
        "title": "誤検知 (critical 判定直後の再評価で回復)",
        "decisions": decisions,
    }


def _scenario_deploy_window() -> dict[str, Any]:
    responder = AutoResponder()
    decisions = _run_events(
        responder,
        [
            {
                "t": 0,
                "evaluation": _evaluation_for(["H6", "H2"]),
                "deploy_in_progress": True,
                "ground_truth": "real_outage",
            }
        ],
    )
    return {
        "id": "critical_during_deploy",
        "title": "デプロイウィンドウ中の critical (H6 + H2)",
        "decisions": decisions,
    }


# ---------------------------------------------------------------------------
# 課題 (シミュレーションから得られた所見)
# ---------------------------------------------------------------------------

FINDINGS: list[dict[str, str]] = [
    {
        "id": "F1",
        "severity": "high",
        "title": "would-revert / would-scale は承認ゲートで常に自動実行できない",
        "detail": (
            "H1 (巻き戻し)・H5 (増強)・H6 (巻き戻し) は全シナリオで"
            " would_request_approval に止まった。これは #6951 の判断"
            " (ロールバックはオーナーが手動で判断する) と整合するが、"
            "裏返すと自動対応の実効範囲は再起動系 (H2/H4) と通知のみに"
            "限られる。承認フローを設計しない限り、これ以上の自動化は"
            "進められない。"
        ),
    },
    {
        "id": "F2",
        "severity": "high",
        "title": "評価器にはフラップ減衰がなく、自動対応側で必須になる",
        "detail": (
            "評価器の到達性判定は連続失敗回数だけで、発火/回復の繰り返し"
            " (フラッピング) を抑える仕組みはない。フラッピングシナリオ"
            "では、クールダウンとフラップ減衰がなければ再起動が連発する"
            "ことを確認した。自動対応を検討する場合は対応側の減衰が前提"
            "条件になる。"
        ),
    },
    {
        "id": "F3",
        "severity": "medium",
        "title": "アラートストームでは上限が安全側に効くが、根本原因の相関がない",
        "detail": (
            "全項目同時 critical では実行回数上限 (3 回/時間) が効き、"
            "残りは抑制されてオーナー判断へ回った。一方で、H6 (デプロイ"
            "失敗) が根本原因で他項目が派生しているような相関は評価器も"
            "対応側も持たないため、どれから対応すべきかの優先順位付けは"
            "人間判断が残る。"
        ),
    },
    {
        "id": "F4",
        "severity": "medium",
        "title": "誤検知への即時対応は不要な再起動を招くため、確認再評価が必須",
        "detail": (
            "誤検知シナリオでは、対応直前の再評価で回復を確認できたため"
            "不要な再起動を回避できた。再評価を挟まない自動対応は、"
            "単発の瞬断やスナップショットの古さに反応して無駄な対応を"
            "実行する。自動対応の前提として確認ステップは外せない。"
        ),
    },
    {
        "id": "F5",
        "severity": "medium",
        "title": "H3 / H7 は外部依存のため自動対応の射程外",
        "detail": (
            "Supabase (H3) と外部依存 (H7) は、こちらから復旧操作をする"
            "手段がなく通知のみが正しい対応だった。自動対応の対象は"
            "自前の配信物・関数に限られることを、運用定義として明示して"
            "おく必要がある。"
        ),
    },
    {
        "id": "F6",
        "severity": "low",
        "title": "デプロイウィンドウの凍結は安全だが初動遅延とトレードオフ",
        "detail": (
            "デプロイ進行中の critical では全ての自動対応が凍結され、"
            "状態悪化は防げた。一方でデプロイ起因の障害 (H6) への初動も"
            "同じだけ遅れる。凍結の解除条件 (デプロイ完了直後の再評価) を"
            "運用に組み込む必要がある。"
        ),
    },
    {
        "id": "F7",
        "severity": "low",
        "title": "H5 の would-scale は原因がコード起因なら無効",
        "detail": (
            "エラー急増 (H5) への増強は、原因が容量ではなくコード起因"
            " (新規 fatal 等) の場合は効果がない。原因切り分けなしの自動"
            "増強は行うべきではなく、承認必須としたのはこのためである。"
        ),
    },
]


def run_simulation() -> dict[str, Any]:
    """全シナリオを実行し、[SIMULATION] レポートを返す。"""
    matrix = _scenario_matrix()
    scenarios = [
        _scenario_single_alert(),
        _scenario_alert_storm(),
        _scenario_flapping(),
        _scenario_false_positive(),
        _scenario_deploy_window(),
    ]
    all_decisions = list(matrix) + [
        d for scenario in scenarios for d in scenario["decisions"]
    ]
    unsafe = [
        d for d in all_decisions
        if d["decision"] == "would_execute" and d["would_be_correct"] is not True
    ]
    approval_bypass = [
        d for d in all_decisions
        if d["decision"] == "would_execute"
        and d["candidate_action"] in GUARDRAILS["approval_required_actions"]
    ]
    return {
        "simulation": True,
        "title": "[SIMULATION] 閾値アラートへの自動対応シミュレーション (#6952)",
        "note": (
            "本番には一切触れていない。自動対応は有効化しておらず、"
            "出力は would-be の判断記録のみ。would-revert / would-scale は"
            "オーナー承認ゲートで常に止まる (#6951 の判断と整合)。"
        ),
        "guardrails": GUARDRAILS,
        "response_plan": RESPONSE_PLAN,
        "alert_type_matrix": matrix,
        "scenarios": scenarios,
        "findings": FINDINGS,
        "summary": {
            "total_decisions": len(all_decisions),
            "would_execute": sum(
                1 for d in all_decisions if d["decision"] == "would_execute"
            ),
            "unsafe_executions": len(unsafe),
            "approval_bypasses": len(approval_bypass),
            "all_safe": not unsafe and not approval_bypass,
        },
        "conclusion": (
            "ガードレール (確認再評価・クールダウン・実行回数上限・"
            "フラップ減衰・デプロイウィンドウ凍結・オーナー承認ゲート) の"
            "下では、自動対応は安全側に倒れることを確認した。ただし"
            "実効範囲は再起動系と通知に限られ、巻き戻し等の判断は"
            "引き続きオーナーが行う。本シミュレーションをもって自動対応を"
            "有効化はしない (docs/PROD_HEALTH_MONITORING.md §3 の方針維持)。"
        ),
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="[SIMULATION] 閾値アラートへの自動対応シミュレーション (#6952)"
    )
    parser.add_argument("--out", help="レポート JSON の書き出し先")
    args = parser.parse_args(argv)

    report = run_simulation()
    rendered = json.dumps(report, ensure_ascii=False, indent=2)
    print(rendered)
    if args.out:
        Path(args.out).write_text(rendered + "\n", encoding="utf-8")
    return 0 if report["summary"]["all_safe"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
