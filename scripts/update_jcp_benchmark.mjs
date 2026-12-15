// 日本共産党の都道府県別 地方議員数 (合計) を公式「地方議員数」ページ
// (https://www.jcp.or.jp/giin_num/) からスクレイプし、
// assets/data/jcp_local_members.json を更新する。
//
// 日次 cron (.github/workflows/jcp-member-tracker-queue.yml) から実行される。
// 一覧ページは静的 HTML の単一表 (都道府県 × 議員種別) で、都道府県別人数は
// 表の「合計」列が正本。議員名簿ページ (/list/pref/<番号>) は自治体単位に
// 分かれており人数集計には使わない。
// なお公式表は合計列の単純合計 (2,139) と表末の総合計 (2,138) に 1 名の
// 不一致がある (神奈川行の内訳合計 60 に対して合計 61)。本スクリプトは
// 都道府県別「合計」列を一貫して採用する。
//
// 出力 JSON はタイムスタンプを含めず、件数が変化したときだけ diff が出る。
// 取得失敗や明らかな異常値 (大量欠落) では書き込まず exit 1 して既存データを守る。

import { writeFile, readFile, mkdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const BASE_URL = "https://www.jcp.or.jp/giin_num/";
const USER_AGENT =
  "my_web_app jcp-benchmark/1.0 (+https://my-web-app-b67f4.web.app/)";
const FETCH_TIMEOUT_MS = 20000;
const FETCH_RETRIES = 2;

// 取得失敗 (サイト構造変化やダウン) で良データを潰さないためのサニティ下限。
// 公式表の実績は 47 都道府県 / 合計 2,138 名 (2026-12-01 現在)。
const MIN_PREFECTURES = 40;
const MIN_TOTAL_MEMBERS = 1500;

const PREFECTURES = [
  "北海道", "青森県", "岩手県", "宮城県", "秋田県", "山形県", "福島県",
  "茨城県", "栃木県", "群馬県", "埼玉県", "千葉県", "東京都", "神奈川県",
  "新潟県", "富山県", "石川県", "福井県", "山梨県", "長野県", "岐阜県",
  "静岡県", "愛知県", "三重県", "滋賀県", "京都府", "大阪府", "兵庫県",
  "奈良県", "和歌山県", "鳥取県", "島根県", "岡山県", "広島県", "山口県",
  "徳島県", "香川県", "愛媛県", "高知県", "福岡県", "佐賀県", "長崎県",
  "熊本県", "大分県", "宮崎県", "鹿児島県", "沖縄県",
];

function prefectureSlug(prefecture) {
  return prefecture === "北海道" ? prefecture : prefecture.replace(/[都府県]$/u, "");
}

const PREFECTURE_BY_SLUG = new Map(
  PREFECTURES.map((prefecture) => [prefectureSlug(prefecture), prefecture]),
);

function stripTags(fragment) {
  return fragment
    .replace(/<[^>]*>/g, "")
    .replace(/&nbsp;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/\s+/g, " ")
    .trim();
}

function parseCountCell(text) {
  const digits = text.replace(/[^0-9]/g, "");
  if (!digits) return null;
  const value = Number.parseInt(digits, 10);
  return Number.isSafeInteger(value) ? value : null;
}

// 表の各行について、先頭セルが都道府県名 (短縮形) であれば第2セル (合計) を人数とする。
function parseJcpMemberTable(html) {
  const counts = new Map();
  for (const rowMatch of html.matchAll(/<tr[^>]*>([\s\S]*?)<\/tr>/gi)) {
    const cells = [...rowMatch[1].matchAll(/<t[dh][^>]*>([\s\S]*?)<\/t[dh]>/gi)]
      .map((cell) => stripTags(cell[1]));
    if (cells.length < 2) continue;
    const prefecture = PREFECTURE_BY_SLUG.get(cells[0]);
    if (!prefecture || counts.has(prefecture)) continue;
    const count = parseCountCell(cells[1]);
    if (count === null) continue;
    counts.set(prefecture, count);
  }
  return counts;
}

async function fetchText(url) {
  let lastError = null;
  for (let attempt = 1; attempt <= FETCH_RETRIES; attempt += 1) {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), FETCH_TIMEOUT_MS);
    try {
      const response = await fetch(url, {
        headers: { "User-Agent": USER_AGENT },
        redirect: "follow",
        signal: controller.signal,
      });
      if (!response.ok) {
        throw new Error(`HTTP ${response.status} for ${url}`);
      }
      return await response.text();
    } catch (error) {
      lastError = error;
      if (attempt < FETCH_RETRIES) {
        await new Promise((resolve) => setTimeout(resolve, 500));
      }
    } finally {
      clearTimeout(timeout);
    }
  }
  throw lastError ?? new Error(`Failed to fetch ${url}`);
}

function parseSnapshotOutArg(argv) {
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--snapshot-out") {
      const next = argv[i + 1];
      if (!next || next.startsWith("--")) {
        throw new Error("--snapshot-out requires a file path.");
      }
      return next;
    }
    if (arg.startsWith("--snapshot-out=")) {
      const value = arg.slice("--snapshot-out=".length);
      if (!value) {
        throw new Error("--snapshot-out= requires a non-empty file path.");
      }
      return value;
    }
  }
  return null;
}

async function main() {
  const snapshotOut = parseSnapshotOutArg(process.argv.slice(2));
  const html = await fetchText(BASE_URL);
  const counts = parseJcpMemberTable(html);

  // Key by the short prefecture name (都/府/県 を除いた名称) to match the
  // tracker payload naming (例: '東京' / '大阪' / '北海道')。
  const byPrefecture = {};
  let total = 0;
  for (const prefecture of PREFECTURES) {
    const count = counts.get(prefecture);
    if (count != null && count > 0) {
      byPrefecture[prefectureSlug(prefecture)] = count;
      total += count;
    }
  }
  const okCount = Object.keys(byPrefecture).length;

  console.log(`Scraped ${okCount}/${PREFECTURES.length} prefectures, total ${total} members.`);

  if (okCount < MIN_PREFECTURES || total < MIN_TOTAL_MEMBERS) {
    console.error(
      `Sanity check failed (prefectures=${okCount} < ${MIN_PREFECTURES} or total=${total} < ${MIN_TOTAL_MEMBERS}); refusing to overwrite existing data.`,
    );
    process.exit(1);
  }

  const payload = { source: BASE_URL, prefectures: byPrefecture };
  const json = `${JSON.stringify(payload, null, 2)}\n`;

  if (snapshotOut) {
    await mkdir(dirname(snapshotOut), { recursive: true });
    await writeFile(snapshotOut, json, "utf8");
    console.log(`Wrote snapshot payload to ${snapshotOut}`);
    return;
  }

  const outputPath = join(
    dirname(fileURLToPath(import.meta.url)),
    "..",
    "assets",
    "data",
    "jcp_local_members.json",
  );

  let previous = "";
  try {
    previous = await readFile(outputPath, "utf8");
  } catch {
    previous = "";
  }
  if (previous === json) {
    console.log("No change in JCP local member counts.");
    return;
  }
  await writeFile(outputPath, json, "utf8");
  console.log(`Wrote ${outputPath}`);
}

await main();
