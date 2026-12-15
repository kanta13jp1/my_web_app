#!/usr/bin/env python3
"""自動ロールバックのシミュレーションハーネス (Issue #6951).

docs/PROD_HEALTH_MONITORING.md (#6949) §3 は「critical でも自動ロール
バックは行わない。ロールバックは #6951 のシミュレーションで安全性を
検証してから判断する」と定めている。本ハーネスはそのシミュレーション
であり、本番には一切触れない:

- 作業領域は呼び出し側が指定するサンドボックス (一時ディレクトリ)
  の中だけ。リポジトリ直下や本番パスへの実行はガードで拒否する。
- ネットワーク・外部コマンド・デプロイは行わない。「デプロイ」は
  サンドボックス内の `live/` ディレクトリへのファイル配置で模擬する。
- レポートには必ず simulation=True と [SIMULATION] を明記する。

手順 (実ロールバック手順と同じ並びをサンドボックスで再現する):

1. 前状態のスナップショット取得 (live/ -> backup/, マニフェスト記録)
2. 障害のある新リリースのデプロイを模擬 (live/ を v2 で置換)
3. 検知: scripts/health_alerts.py の評価器に障害スナップショットと
   deploy-prod failure を渡し、critical / alert=True を確認する
4. ロールバック: backup/ を live/ へ復元する (追加ファイルも除去)
5. 検証: 復元後のマニフェスト (ファイル集合 + SHA-256) が前状態と
   完全一致すること、評価器が正常系 (overall=ok / alert=False) に
   戻ることを確認する

受け入れ条件 (#6951): シミュレーションで前状態へ戻せることが確認
できること — 手順 5 の完全一致がその証跡になる。
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import shutil
import tempfile
from pathlib import Path
from typing import Any

_ROOT = Path(__file__).resolve().parents[1]
_SPEC = importlib.util.spec_from_file_location(
    "health_alerts", _ROOT / "scripts" / "health_alerts.py"
)
health_alerts = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(health_alerts)

# リリース内容のフィクスチャ。実ファイルではなく、バージョンを刻んだ
# 決定的な内容で「デプロイ物」を模擬する。v2 は v1 と全ファイルが異なり、
# v1 に無いファイル (broken.js) を含む — ロールバックで除去されることも
# 検証対象にするため。
_RELEASE_FILES: dict[str, dict[str, str]] = {
    "v1": {
        "index.html": "<html><body>my_web_app v1 (known good)</body></html>\n",
        "main.dart.js": "// build v1\nconsole.log('v1');\n",
        "version.json": '{"version": "1.0.0", "channel": "stable"}\n',
    },
    "v2": {
        "index.html": "<html><body>my_web_app v2 (faulty)</body></html>\n",
        "main.dart.js": "// build v2\nthrow new Error('v2 boot failure');\n",
        "version.json": '{"version": "2.0.0", "channel": "stable"}\n',
        "broken.js": "// introduced by the faulty v2 deploy\n",
    },
}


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


def _faulty_snapshot() -> tuple[dict[str, Any], dict[str, Any]]:
    health, infra = _healthy_snapshot()
    health["infra"]["firebase"] = {"code": "000", "ok": False}
    health["infra"]["get-home-dashboard"] = {"code": "500", "ok": False}
    infra["firebase"] = {"code": "000", "ok": False}
    return health, infra


def _write_release(target: Path, version: str) -> None:
    if target.exists():
        shutil.rmtree(target)
    target.mkdir(parents=True)
    for name, content in _RELEASE_FILES[version].items():
        (target / name).write_text(content, encoding="utf-8")


def _manifest(directory: Path) -> dict[str, str]:
    """ディレクトリ内の相対パス -> SHA-256。前状態との完全一致判定用。"""
    result: dict[str, str] = {}
    for path in sorted(directory.rglob("*")):
        if path.is_file():
            rel = path.relative_to(directory).as_posix()
            result[rel] = hashlib.sha256(path.read_bytes()).hexdigest()
    return result


def _copy_tree(source: Path, target: Path) -> None:
    if target.exists():
        shutil.rmtree(target)
    shutil.copytree(source, target)


def _check_sandbox(root: Path) -> Path:
    """サンドボックス外への書き込みを防ぐガード。

    - リポジトリ直下そのものは拒否する (本番相当のツリーを壊さない)。
    - 解決済みパスがリポジトリ内の既存ディレクトリを指す場合は、
      一時領域として明示された場合のみ許可する。テスト/CI は常に
      tempfile 配下を使う。
    """
    resolved = root.resolve()
    if resolved == _ROOT or _ROOT in resolved.parents:
        raise ValueError(
            "refusing to run the rollback simulation inside the repository "
            f"tree: {resolved}"
        )
    tmp_root = Path(tempfile.gettempdir()).resolve()
    if tmp_root not in resolved.parents and resolved != tmp_root:
        raise ValueError(
            "rollback simulation root must be inside the system temp dir: "
            f"{resolved}"
        )
    return resolved


def run_simulation(root: Path) -> dict[str, Any]:
    """ロールバック・シミュレーションを 1 回実行し、レポートを返す。"""
    sandbox = _check_sandbox(root)
    live = sandbox / "live"
    backup = sandbox / "backup"

    steps: list[dict[str, Any]] = []

    # 0. 前状態 (既知の正常リリース v1) がデプロイ済みの状態を作る。
    _write_release(live, "v1")
    pre_manifest = _manifest(live)
    healthy_health, healthy_infra = _healthy_snapshot()
    pre_health = health_alerts.evaluate_health(
        healthy_health,
        healthy_infra,
        healthy_health,
        healthy_infra,
        {"deploy_prod_status": "success"},
    )
    steps.append(
        {
            "step": "initial_state",
            "detail": "known-good release v1 deployed in sandbox live/",
            "health_overall": pre_health["overall"],
        }
    )

    # 1. ロールバック先になる前状態スナップショットを取得する。
    _copy_tree(live, backup)
    steps.append(
        {
            "step": "snapshot",
            "detail": "pre-deploy state copied to backup/",
            "files": sorted(pre_manifest),
        }
    )

    # 2. 障害のある新リリース v2 のデプロイを模擬する。
    _write_release(live, "v2")
    faulty_manifest = _manifest(live)
    steps.append(
        {
            "step": "faulty_deploy",
            "detail": "faulty release v2 deployed in sandbox live/",
            "state_changed": faulty_manifest != pre_manifest,
        }
    )

    # 3. 検知: 評価器が障害を critical と判定しアラート条件になること。
    faulty_health, faulty_infra = _faulty_snapshot()
    detection = health_alerts.evaluate_health(
        faulty_health,
        faulty_infra,
        faulty_health,
        faulty_infra,
        {"deploy_prod_status": "failure"},
    )
    steps.append(
        {
            "step": "detection",
            "detail": "evaluator verdict for the faulty state",
            "health_overall": detection["overall"],
            "alert": detection["alert"],
        }
    )

    # 4. ロールバック: バックアップを live/ へ復元する。
    _copy_tree(backup, live)
    restored_manifest = _manifest(live)
    steps.append(
        {
            "step": "rollback",
            "detail": "backup/ restored into live/ (files added by v2 removed)",
        }
    )

    # 5. 検証: 前状態と完全一致し、評価器が正常系に戻ること。
    post_health = health_alerts.evaluate_health(
        healthy_health,
        healthy_infra,
        healthy_health,
        healthy_infra,
        {"deploy_prod_status": "success"},
    )
    restored = restored_manifest == pre_manifest
    steps.append(
        {
            "step": "verification",
            "detail": "restored manifest compared with the pre-deploy manifest",
            "manifest_equal": restored,
            "health_overall": post_health["overall"],
            "alert": post_health["alert"],
        }
    )

    return {
        "simulation": True,
        "title": "[SIMULATION] 自動ロールバック シミュレーション (#6951)",
        "note": (
            "本番には一切触れていない。デプロイ/ロールバックはサンド"
            "ボックス内ディレクトリのファイル配置で模擬した。"
        ),
        "steps": steps,
        "pre_state_manifest": pre_manifest,
        "faulty_state_manifest": faulty_manifest,
        "restored_state_manifest": restored_manifest,
        "detection_overall": detection["overall"],
        "detection_alert": detection["alert"],
        "post_rollback_overall": post_health["overall"],
        "post_rollback_alert": post_health["alert"],
        "restored": restored,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="[SIMULATION] 自動ロールバックのシミュレーション (#6951)"
    )
    parser.add_argument(
        "--root",
        help="サンドボックスのルート (一時ディレクトリ配下のみ許可)",
    )
    parser.add_argument("--out", help="レポート JSON の書き出し先")
    args = parser.parse_args(argv)

    if args.root:
        root = Path(args.root)
        report = run_simulation(root)
    else:
        with tempfile.TemporaryDirectory(prefix="rollback-sim-") as tmp:
            report = run_simulation(Path(tmp))

    rendered = json.dumps(report, ensure_ascii=False, indent=2)
    print(rendered)
    if args.out:
        Path(args.out).write_text(rendered + "\n", encoding="utf-8")
    return 0 if report["restored"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
