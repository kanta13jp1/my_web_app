#!/usr/bin/env python3
"""実在ルートのみの sitemap.xml を生成する (SEO 監査 H3: 肥大・陳腐化の解消)。

旧 web/sitemap.xml は 1990 URL のうち約 88% が実体のない /vs-* (routeless、
LandingPage にフォールバック) で、クロールバジェットを浪費し品質シグナルを毀損して
いた。本スクリプトは (1) トップ、(2) 厳選 prerender 済み /vs-<slug> (comparison-
routes.json)、(3) 実在する公開ルートのみを含む sitemap を生成する。lastmod は
public-routes.json で重要な更新日を明示できる URL だけに付ける。デプロイ日を全 URL
へ流用しないことで、実際のページ更新と一致するクロールシグナルを保つ。

使い方:
  # 生成してリポジトリの正本を更新
  python scripts/generate_sitemap.py --out web/sitemap.xml --date 2026-07-09
  # CI: build 済みディレクトリにも出力 (flutter build web の後)
  python scripts/generate_sitemap.py --out build/web/sitemap.xml
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

# 実在する公開ルート (client-side でも real な Flutter ページを描画するもの)。
# doorway 化していた routeless URL は含めない。(path, priority, changefreq)
PUBLIC_ROUTES: list[tuple[str, str, str]] = [
    ("/", "1.0", "daily"),
    ("/shop", "0.9", "weekly"),
    ("/competitors", "0.8", "weekly"),
    ("/blog", "0.8", "daily"),
    ("/public-memos", "0.7", "daily"),
    ("/ai-university", "0.7", "weekly"),
    ("/gemini-university", "0.7", "weekly"),
    ("/ai-university-content", "0.6", "weekly"),
    ("/ai-university-ranking", "0.6", "weekly"),
    ("/ai-university-voice", "0.6", "weekly"),
    ("/project-gantt", "0.6", "daily"),
    ("/development-achievements", "0.6", "weekly"),
    ("/tech-blog-tracker", "0.5", "daily"),
    ("/real-world-danshari", "0.5", "weekly"),
    ("/ai-image-generator", "0.5", "weekly"),
    ("/public-guitar-gallery", "0.5", "weekly"),
    ("/philosophy", "0.5", "monthly"),
    ("/subscription-billing", "0.5", "monthly"),
    ("/privacy", "0.4", "monthly"),
    ("/terms", "0.4", "monthly"),
    ("/tokusho", "0.4", "monthly"),
    ("/ai-dev-principles", "0.5", "monthly"),
    ("/referral", "0.4", "monthly"),
]


# ストア商品詳細 (実在する /shop/product?product_id=... ルート)。
# prerender 対象ではないため PUBLIC_ROUTES には入れない。(path, priority, changefreq)
SHOP_PRODUCT_ROUTES: list[tuple[str, str, str]] = [
    ("/shop/product?product_id=puzzle-book-maze-adventure", "0.7", "weekly"),
    ("/shop/product?product_id=puzzle-book-word-search-quest", "0.7", "weekly"),
    ("/shop/product?product_id=puzzle-book-sudoku-adventure", "0.7", "weekly"),
    ("/shop/product?product_id=puzzle-book-cute-animals-coloring", "0.7", "weekly"),
    ("/shop/product?product_id=puzzle-book-dot-to-dot-adventure", "0.7", "weekly"),
]


# Flutter ルートではない実在の静的ページ (web/<path>/index.html が正本)。
# prerender 対象ではないため PUBLIC_ROUTES には入れない。(path, priority, changefreq)
STATIC_PAGES: list[tuple[str, str, str]] = [
    ("/music/future-funk", "0.6", "weekly"),
]

# prerender 対象外ルート (トップ・ゲーム一覧・静的ページ) の検証済み lastmod。
# prerender 対象ルートの lastmod は public-routes.json の date_modified が正本。
# 2026-12-24 SEO監査で更新を確認。
# 2026-12-28 SEO監査第2回: ゲーム追加・更新コミットの日付(JST)で検証。
# Day8 yuki-usagi-run 12-24 / Day9 christmas-beat 12-25 /
# Day10 otoshidama-maze 修正版反映 12-27 / Day11 yukihori-treasure 12-27 /
# kyusu-splash 機能追加 12-27。/games ハブは Day11 追加日の 12-27。
VERIFIED_LASTMODS: dict[str, str] = {
    "/": "2026-12-24",
    "/games": "2027-01-02",
    "/games/yuki-usagi-run": "2026-12-24",
    "/games/christmas-beat": "2026-12-25",
    "/games/otoshidama-maze": "2026-12-27",
    "/games/yukihori-treasure": "2026-12-27",
    "/games/yukidama-mato": "2026-12-28",
    "/games/chigau-yukidaruma": "2026-12-30",
    "/games/osouji-bunbetsu": "2026-12-30",
    "/games/osechi-tower": "2026-12-31",
    "/games/hatsumode-sugoroku": "2027-01-01",
    "/games/hatsukaruta": "2027-01-02",
    "/games/kyusu-splash": "2026-12-27",
    "/music/future-funk": "2026-12-24",
}


def discover_game_slugs(games_dir: Path) -> list[str]:
    """web/games/<slug>/index.html が実在する公開ゲーム一覧を昇順で返す。"""
    if not games_dir.is_dir():
        return []
    return sorted(
        child.name
        for child in games_dir.iterdir()
        if child.is_dir() and (child / "index.html").is_file()
    )


def build_sitemap(
    base_url: str,
    vs_slugs: list[str],
    fallback_date: str | None,
    public_lastmods: dict[str, str] | None = None,
    *,
    game_slugs: list[str] | None = None,
    include_games_hub: bool = False,
) -> str:
    base = base_url.rstrip("/")
    verified_lastmods = public_lastmods or {}
    lines = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">',
    ]

    def url_entry(
        loc: str,
        priority: str,
        changefreq: str,
        lastmod: str | None,
    ) -> None:
        lines.append("  <url>")
        lines.append(f"    <loc>{loc}</loc>")
        if lastmod:
            lines.append(f"    <lastmod>{lastmod}</lastmod>")
        lines.append(f"    <changefreq>{changefreq}</changefreq>")
        lines.append(f"    <priority>{priority}</priority>")
        lines.append("  </url>")

    for path, priority, changefreq in PUBLIC_ROUTES:
        url_entry(
            f"{base}{path}",
            priority,
            changefreq,
            verified_lastmods.get(path, fallback_date),
        )

    if include_games_hub:
        url_entry(
            f"{base}/games",
            "0.8",
            "daily",
            verified_lastmods.get("/games", fallback_date),
        )

    for slug in game_slugs or []:
        path = f"/games/{slug}"
        url_entry(
            f"{base}{path}",
            "0.6",
            "weekly",
            verified_lastmods.get(path, fallback_date),
        )

    for path, priority, changefreq in SHOP_PRODUCT_ROUTES:
        url_entry(
            f"{base}{path}",
            priority,
            changefreq,
            verified_lastmods.get(path, fallback_date),
        )

    for path, priority, changefreq in STATIC_PAGES:
        url_entry(
            f"{base}{path}",
            priority,
            changefreq,
            verified_lastmods.get(path, fallback_date),
        )

    for slug in vs_slugs:
        url_entry(
            f"{base}/vs-{slug}",
            "0.8",
            "weekly",
            fallback_date,
        )

    lines.append("</urlset>")
    lines.append("")
    return "\n".join(lines)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", required=True, help="出力先 sitemap.xml パス")
    ap.add_argument("--routes", default="web/seo/comparison-routes.json")
    ap.add_argument("--public-routes", default="web/seo/public-routes.json")
    ap.add_argument("--games-dir", default="web/games")
    ap.add_argument("--base-url", default=None)
    ap.add_argument("--date", default=None,
                    help="全URLへ適用する明示的なlastmod (YYYY-MM-DD)。通常は省略")
    args = ap.parse_args(argv)

    config = json.loads(Path(args.routes).read_text(encoding="utf-8"))
    base_url = (args.base_url or config["site"]).rstrip("/")
    vs_slugs = [r["slug"] for r in config["routes"]]

    public_config = json.loads(
        Path(args.public_routes).read_text(encoding="utf-8")
    )
    public_lastmods = {
        **{
            route["path"]: route["date_modified"]
            for route in public_config["routes"]
            if route.get("date_modified")
        },
        **VERIFIED_LASTMODS,
    }

    games_dir = Path(args.games_dir)
    include_games_hub = (games_dir / "index.html").is_file()
    game_slugs = discover_game_slugs(games_dir)

    xml = build_sitemap(
        base_url,
        vs_slugs,
        args.date,
        public_lastmods,
        game_slugs=game_slugs,
        include_games_hub=include_games_hub,
    )
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(xml, encoding="utf-8")
    total = (
        len(PUBLIC_ROUTES)
        + len(SHOP_PRODUCT_ROUTES)
        + len(STATIC_PAGES)
        + (1 if include_games_hub else 0)
        + len(game_slugs)
        + len(vs_slugs)
    )
    dated = xml.count("<lastmod>")
    print(f"wrote {total} URLs to {out} ({dated} verified lastmod values)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
