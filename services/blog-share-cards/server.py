"""Serve Flutter pages with server-rendered social metadata."""
import html
import io
import json
import os
import re
from dataclasses import dataclass
from functools import lru_cache
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from time import monotonic
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import urlopen

SITE = "https://my-web-app-b67f4.web.app"
CORE_HUB = "https://smmkxxavexumewbfaqpy.supabase.co/functions/v1/core-hub"
POST_PATH = "/blog/post"
IMAGE_PATH = "/blog/share-image.png"
ELECTION_PATH = "/local-election-700"
ELECTION_PATHS = (ELECTION_PATH, "/local-election")
ELECTION_IMAGE_PATH = "/election/share-image.png"
ELECTION_TITLE = "地方議員データベース"
ELECTION_DESCRIPTION = (
    "議員名・自治体名で検索できる、全国の地方議員データ。他党との人数比較や"
    "公認予定候補の最新状況も確認できます。投稿の集計よりアプリのほうが更新が早いです。"
)
SIZE = (1200, 630)
ID_PATTERN = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")
IMAGE_PATTERN = re.compile(r"!\[[^\]\n]*\]\((https://[^\s)]+)\)")
HEAD = re.compile(r"<head(\s[^>]*)?>", re.IGNORECASE)
META = re.compile(r'<meta\b[^>]*\b(?:name|property)="([^"]+)"[^>]*>', re.IGNORECASE)
CANONICAL = re.compile(r'<link\b[^>]*\brel="canonical"[^>]*>', re.IGNORECASE)
TITLE = re.compile(r"<title>.*?</title>", re.IGNORECASE | re.DOTALL)


@dataclass(frozen=True)
class Post:
    id: str
    title: str
    excerpt: str
    image: str | None = None
    image_alt: str | None = None

    @property
    def url(self):
        return f"{SITE}{POST_PATH}?id={self.id}"

    @property
    def image_url(self):
        version = sha256(self.title.encode()).hexdigest()[:12]
        return self.image or f"{SITE}{IMAGE_PATH}?id={self.id}&v={version}"


def article_id(query):
    values = parse_qs(query).get("id", [])
    if len(values) != 1:
        return None
    value = values[0].lower()
    return value if ID_PATTERN.fullmatch(value) else None


def article_image(markdown):
    """Accept first-party, publicly served raster assets in the article."""
    for match in IMAGE_PATTERN.finditer(markdown):
        url = match[1]
        target = urlsplit(url)
        if not target.path.lower().endswith((".png", ".jpg", ".jpeg", ".webp")):
            continue
        if target.netloc == urlsplit(SITE).netloc and target.path.startswith("/assets/"):
            return url
        if target.netloc == urlsplit(CORE_HUB).netloc and target.path.startswith("/storage/v1/object/public/"):
            return url
    return None


def cover_image(post):
    """The heading image chosen in the editor; core-hub only returns https URLs."""
    url = str(post.get("coverImageUrl") or "").strip()
    if not url.startswith("https://") or any(char.isspace() or ord(char) < 32 for char in url):
        return None, None
    # An empty host or a non-numeric port would break the card; fall back instead.
    try:
        target = urlsplit(url)
        target.port
    except ValueError:
        return None, None
    if not target.hostname:
        return None, None
    alt = " ".join(str(post.get("coverImageAlt") or "").split())
    return url, alt or None


def fetch_post(post_id):
    query = urlencode({"action": "blog.public.view", "format": "json", "id": post_id})
    try:
        with urlopen(f"{CORE_HUB}?{query}", timeout=5) as response:
            result = json.load(response)
    except HTTPError as error:
        if error.code == 404:
            return None
        raise
    post = result.get("post") or {}
    if not result.get("success") or post.get("id") != post_id:
        raise ValueError("unexpected public article response")
    title = str(post.get("title") or "").strip() or "公式ブログの記事"
    excerpt = " ".join(str(post.get("excerpt") or "").split())[:200]
    # Heading image first, then an image in the article, then the generated card.
    cover, cover_alt = cover_image(post)
    if cover:
        return Post(post_id, title, excerpt, cover, cover_alt)
    return Post(post_id, title, excerpt, article_image(str(post.get("content") or "")))


def fetch_shell():
    # Brief per-instance cache preserves independent Flutter deploys.
    return fetch_shell_window(int(monotonic()) // 30)


@lru_cache(maxsize=2)
def fetch_shell_window(_window):
    with urlopen(f"{SITE}/index.html", timeout=5) as response:
        shell = response.read(2_000_000).decode()
    if not HEAD.search(shell) or "flutter_bootstrap.js" not in shell:
        raise ValueError("unexpected Flutter shell")
    return shell


def render_shell(shell, post):
    """Replace only canonical/title/card metadata, preserving the app shell."""
    return render_page_metadata(
        shell, post.title, post.excerpt, post.url, post.image_url, "article", generated_image=not post.image,
        image_alt=post.image_alt,
    )


def render_election_shell(shell, *, legacy_path=False):
    if legacy_path:
        # Keep the share response at 200 and let Flutter start at its known route.
        route = json.dumps(ELECTION_PATH)
        normalize_url = (
            f"<script>history.replaceState(history.state, '', {route} + "
            "location.search + location.hash);</script>"
        )
        shell = HEAD.sub(lambda match: match[0] + normalize_url, shell, count=1)
    return render_page_metadata(
        shell, ELECTION_TITLE, ELECTION_DESCRIPTION, f"{SITE}{ELECTION_PATH}",
        f"{SITE}{ELECTION_IMAGE_PATH}", "website", generated_image=True,
    )


def render_page_metadata(shell, title, description, url, image_url, og_type, *, generated_image, image_alt=None):
    image_alt = image_alt or title
    metadata = {
        "description": description,
        "og:type": og_type,
        "og:url": url,
        "og:title": title,
        "og:description": description,
        "og:image": image_url,
        "og:image:alt": image_alt,
        "twitter:card": "summary_large_image",
        "twitter:url": url,
        "twitter:title": title,
        "twitter:description": description,
        "twitter:image": image_url,
        "twitter:image:alt": image_alt,
    }
    if generated_image:
        metadata.update({"og:image:type": "image/png", "og:image:width": "1200", "og:image:height": "630"})
    old_image_properties = {"og:image:type", "og:image:width", "og:image:height", "og:image:secure_url"}
    shell = META.sub(
        lambda tag: "" if tag[1].lower() in metadata or tag[1].lower() in old_image_properties else tag[0],
        shell,
    )
    shell = TITLE.sub("", CANONICAL.sub("", shell), count=1)
    tags = [f"<title>{html.escape(title)} | 自分株式会社</title>"]
    tags += [f'<link rel="canonical" href="{html.escape(url, quote=True)}">']
    for key, value in metadata.items():
        attribute = "property" if key.startswith("og:") else "name"
        tags.append(f'<meta {attribute}="{key}" content="{html.escape(value, quote=True)}">')
    return HEAD.sub(lambda match: match[0] + "\n" + "\n".join(tags), shell, count=1)


@lru_cache(maxsize=6)
def title_font(size):
    from PIL import ImageFont

    path = os.environ.get("BLOG_CARD_FONT", "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc")
    return ImageFont.truetype(path, size, index=0)


def render_card(post):
    from PIL import Image, ImageDraw

    colors = ("#186058", "#2E4E80", "#554479", "#8A533C", "#526830")
    accent = colors[int(sha256(post.id.encode()).hexdigest()[:4], 16) % len(colors)]
    image = Image.new("RGB", SIZE, "#F3F4ED")
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, 1200, 17), fill=accent)
    draw.rounded_rectangle((66, 64, 1134, 566), radius=28, fill="#FFFFFF")
    draw.text((115, 108), "自分株式会社  /  公式ブログ", font=title_font(29), fill=accent)
    title = " ".join(post.title.split())
    font = title_font(60)
    lines = []
    line = ""
    for char in title:
        if line and draw.textlength(line + char, font=font) > 952:
            lines.append(line.strip())
            line = ""
        line += char
    if line:
        lines.append(line.strip())
    if len(lines) > 4:
        lines = lines[:4]
        while draw.textlength(lines[-1] + "…", font=font) > 952:
            lines[-1] = lines[-1][:-1]
        lines[-1] += "…"
    for index, line in enumerate(lines):
        draw.text((115, 193 + index * 76), line, font=font, fill="#172621")
    out = io.BytesIO()
    image.save(out, format="PNG", optimize=True)
    return out.getvalue()


@lru_cache(maxsize=1)
def render_election_card():
    from PIL import Image, ImageDraw

    navy = "#152943"
    accent = "#176C72"
    image = Image.new("RGB", SIZE, navy)
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, SIZE[0], 17), fill="#55C0BC")
    draw.rounded_rectangle((66, 64, 1134, 566), radius=28, fill="#FFFFFF")

    draw.text((115, 108), f"自分株式会社 / {ELECTION_TITLE}", font=title_font(29), fill=accent)
    draw.text((115, 203), ELECTION_TITLE, font=title_font(64), fill=navy)
    draw.text((115, 315), "議員名・自治体名で検索できる、", font=title_font(36), fill=navy)
    draw.text((115, 367), "全国の地方議員データ", font=title_font(36), fill=navy)
    draw.line((115, 457, 1085, 457), fill="#D5E5E7", width=2)
    draw.text((115, 485), "目標700人への到達度も毎日更新", font=title_font(29), fill=accent)

    # A location pin sets the election card apart from the article cards.
    draw.ellipse((887, 207, 1065, 385), fill="#E7F3F3")
    draw.polygon(((938, 296), (1014, 296), (976, 354)), fill=accent)
    draw.ellipse((935, 244, 1017, 326), fill=accent)
    draw.ellipse((961, 270, 991, 300), fill="#FFFFFF")

    out = io.BytesIO()
    image.save(out, format="PNG", optimize=True)
    return out.getvalue()


def response_for(path, query, load_post=fetch_post, load_shell=fetch_shell):
    html_type = "text/html; charset=utf-8"
    text_type = "text/plain; charset=utf-8"
    if path == ELECTION_IMAGE_PATH:
        return 200, "image/png", render_election_card()
    if path in ELECTION_PATHS:
        shell = render_election_shell(load_shell(), legacy_path=path != ELECTION_PATH)
        return 200, html_type, shell.encode()
    if path not in (POST_PATH, IMAGE_PATH):
        return 404, text_type, b"Not found"
    post_id = article_id(query)
    try:
        post = load_post(post_id) if post_id else None
    except (URLError, OSError, ValueError):
        if path == IMAGE_PATH:
            return 503, text_type, b"Article unavailable"
        # The Flutter page can still load independently of crawler metadata.
        return 200, html_type, load_shell().encode()
    if path == IMAGE_PATH:
        if not post:
            return 404, text_type, b"Not found"
        return 200, "image/png", render_card(post)
    shell = load_shell()
    if not post:
        return 404, html_type, HEAD.sub(
            lambda tag: tag[0] + '<meta name="robots" content="noindex">', shell, count=1
        ).encode()
    return 200, html_type, render_shell(shell, post).encode()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        target = urlsplit(self.path)
        try:
            status, content_type, body = response_for(target.path, target.query)
        except (OSError, ValueError):
            status, content_type, body = 503, "text/plain; charset=utf-8", b"Temporarily unavailable"
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    do_HEAD = do_GET


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", int(os.environ.get("PORT", "8080"))), Handler).serve_forever()