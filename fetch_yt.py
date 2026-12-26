import concurrent.futures
import csv
import json
import re
import time
from datetime import datetime
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import yt_dlp


CHANNEL_URL = 'https://www.youtube.com/@DPFP_sub'
CHANNEL_TABS = ['shorts', 'videos', 'streams']
TABLE_PATH = Path('updated_table.tsv')
OUTPUT_PATH = Path('yt_results.json')
DISCOVERY_LIMIT = 60
MAX_WORKERS = 4
# datacenter IP からの取得は yt-dlp の既定クライアントが bot-block
# (Sign in to confirm you're not a bot) で全滅することがある
# (2026-12-23/25/26 run)。取得できない場合は別 player client で
# 順に再試行する。None は yt-dlp 既定。
PLAYER_CLIENTS: list[str | None] = [None, 'tv', 'web_safari', 'mweb']
GENERIC_TAGS = {
    '国民民主党',
    'live',
    'live配信',
    'shorts',
}


def extract_video_id(url: str) -> str | None:
    if not url:
        return None

    parsed = urlparse(url)
    if parsed.hostname in {'youtu.be'}:
        return parsed.path.lstrip('/') or None
    if parsed.path == '/watch':
        return parse_qs(parsed.query).get('v', [None])[0]
    match = re.search(r'/shorts/([^/?]+)', parsed.path)
    if match:
        return match.group(1)
    return None


def load_existing_urls() -> dict[str, str]:
    if not TABLE_PATH.exists():
        return {}

    tracked: dict[str, str] = {}
    with TABLE_PATH.open('r', encoding='utf-8', newline='') as f:
        rows = list(csv.reader(f, delimiter='\t'))

    for row in rows[3:]:
        if len(row) < 2:
            continue
        url = row[1].strip()
        video_id = extract_video_id(url)
        if video_id and video_id not in tracked:
            tracked[video_id] = url
    return tracked


def extract_with_fallback(url: str, base_opts: dict) -> dict | None:
    """player client を切り替えながら extract_info する。

    bot-block 時は ignoreerrors により info が None になるため、
    次のクライアントで再試行する。全滅したら None。
    """
    for client in PLAYER_CLIENTS:
        opts = dict(base_opts)
        if client is not None:
            opts['extractor_args'] = {'youtube': {'player_client': [client]}}
        try:
            with yt_dlp.YoutubeDL(opts) as ydl:
                info = ydl.extract_info(url, download=False)
        except Exception:
            info = None
        if info:
            return info
    return None


def discover_channel_urls() -> dict[str, str]:
    discovered: dict[str, str] = {}
    ydl_opts = {
        'quiet': True,
        'extract_flat': True,
        'skip_download': True,
        'ignoreerrors': True,
        'playlistend': DISCOVERY_LIMIT,
    }

    for tab in CHANNEL_TABS:
        tab_url = f'{CHANNEL_URL}/{tab}'
        info = extract_with_fallback(tab_url, ydl_opts)
        entries = (info or {}).get('entries') or []
        for entry in entries:
            if not entry:
                continue
            video_id = entry.get('id') or extract_video_id(
                entry.get('url') or entry.get('webpage_url') or '',
            )
            if not video_id:
                continue
            if tab == 'shorts':
                discovered.setdefault(
                    video_id,
                    f'https://www.youtube.com/shorts/{video_id}',
                )
            else:
                discovered.setdefault(
                    video_id,
                    f'https://www.youtube.com/watch?v={video_id}',
                )
    return discovered


def classify_content_type(info: dict, requested_url: str) -> str:
    lower_url = requested_url.lower()
    if '/shorts/' in lower_url:
        return 'short'

    live_status = str(info.get('live_status') or '').lower()
    if info.get('was_live') or live_status in {'is_live', 'was_live', 'post_live'}:
        return 'live'

    return 'video'


def format_published_label(info: dict) -> str:
    upload_date = str(info.get('upload_date') or '')
    if len(upload_date) == 8 and upload_date.isdigit():
        return f'{int(upload_date[4:6])}月{int(upload_date[6:8])}日'

    timestamp = info.get('timestamp')
    if isinstance(timestamp, (int, float)):
        dt = datetime.fromtimestamp(timestamp)
        return f'{dt.month}月{dt.day}日'

    return ''


def extract_performers(title: str) -> str:
    tags = re.findall(r'#([^\s#]+)', title)
    performers = []
    for tag in tags:
        normalized = tag.strip()
        if not normalized:
            continue
        if normalized.lower() in GENERIC_TAGS:
            continue
        if normalized not in performers:
            performers.append(normalized)
    return '\n'.join(performers)


def to_int_or_blank(value: object) -> int | str:
    return value if isinstance(value, int) else ''


def fetch_channel_info() -> dict:
    ydl_opts = {
        'quiet': True,
        'extract_flat': True,
        'skip_download': True,
        'ignoreerrors': True,
    }
    info = extract_with_fallback(CHANNEL_URL, ydl_opts)

    return {
        'url': CHANNEL_URL,
        'subscribers': (info or {}).get('channel_follower_count')
        or (info or {}).get('subscriber_count')
        or '',
    }


def fetch_video_info(url: str) -> dict:
    ydl_opts = {
        'quiet': True,
        'skip_download': True,
        'ignoreerrors': True,
    }
    try:
        info = extract_with_fallback(url, ydl_opts)

        if not info:
            return {'url': url, 'error': 'No info'}

        video_id = info.get('id') or extract_video_id(url)
        if not video_id:
            return {'url': url, 'error': 'Missing video id'}

        content_type = classify_content_type(info, url)
        return {
            'video_id': video_id,
            'url': url,
            'content_type': content_type,
            'published_label': format_published_label(info),
            'title': str(info.get('title') or ''),
            'performers': extract_performers(str(info.get('title') or '')),
            'upload_date': str(info.get('upload_date') or ''),
            'timestamp': info.get('timestamp') or '',
            'views': to_int_or_blank(info.get('view_count')),
            'likes': to_int_or_blank(info.get('like_count')),
            'comments': to_int_or_blank(info.get('comment_count')),
        }
    except Exception as exc:
        return {'url': url, 'error': str(exc)}


def build_fetch_urls() -> list[str]:
    tracked = load_existing_urls()
    discovered = discover_channel_urls()

    for video_id, url in discovered.items():
        tracked.setdefault(video_id, url)

    return list(tracked.values())


def fetch_once() -> tuple[dict, list, list]:
    channel = fetch_channel_info()
    video_urls = build_fetch_urls()

    videos = []
    errors = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=MAX_WORKERS) as executor:
        future_map = {
            executor.submit(fetch_video_info, url): url
            for url in video_urls
        }
        for future in concurrent.futures.as_completed(future_map):
            result = future.result()
            if result.get('error'):
                errors.append(result)
                print(f"Failed {result['url']}: {result['error']}")
                continue
            videos.append(result)
            print(f"Fetched {result['url']}")

    videos.sort(
        key=lambda item: (
            str(item.get('upload_date') or ''),
            str(item.get('video_id') or ''),
        ),
    )

    return channel, videos, errors


def main() -> None:
    # yt-dlp bot-block 等で取得0件になることがある (2026-12-23 run
    # 51281452069、2026-12-25 17:18 JST 失敗)。0件なら間隔を空けて
    # 最大3回まで再取得する。それでも0件なら結果はそのまま書き出し、
    # update_tsv.py の fail-closed ガードで TSV 上書きを止める。
    channel, videos, errors = fetch_once()
    for attempt in (2, 3):
        if videos:
            break
        wait = (attempt - 1) * 60
        print(f'取得0件 (errors={len(errors)})。{wait}秒待って再取得 {attempt}/3')
        time.sleep(wait)
        channel, videos, errors = fetch_once()

    payload = {
        'generated_at': datetime.utcnow().isoformat(timespec='seconds') + 'Z',
        'channel': channel,
        'videos': videos,
        'errors': errors,
    }

    with OUTPUT_PATH.open('w', encoding='utf-8') as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)

    print(
        json.dumps(
            {
                'videos_fetched': len(videos),
                'errors': len(errors),
                'subscribers': channel.get('subscribers', ''),
            },
            ensure_ascii=False,
        ),
    )


if __name__ == '__main__':
    main()
