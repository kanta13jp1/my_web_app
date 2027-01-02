import io
import json
import unittest
from unittest.mock import Mock, patch

from PIL import Image
from server import (
    CORE_HUB, IMAGE_PATH, POST_PATH, SITE, Handler, Post, article_id, article_image,
    fetch_post, render_card, render_shell, response_for,
)

ID = "084f8750-1860-4034-b0d5-11423f6f593a"
OTHER = "78c8f0ee-03d1-49b5-9f17-177265668962"
SHELL = '''<!doctype html><html><head>
<title>Home</title><link rel="canonical" href="https://example.com">
<meta
  property="og:image"
  content="https://example.com/home.png">
<meta property="twitter:image" content="https://example.com/home.png">
<meta property="og:image:width" content="42">
</head><body><script src="flutter_bootstrap.js"></script></body></html>'''


class BlogShareCardTest(unittest.TestCase):
    def test_shell_keeps_app_and_escapes_article_fields(self):
        post = Post(ID, '記事 "A" <script>', 'A & B')
        page = render_shell(SHELL, post)
        self.assertEqual(page.count('property="og:image"'), 1)
        self.assertNotIn("home.png", page)
        self.assertIn('content="記事 &quot;A&quot; &lt;script&gt;"', page)
        self.assertIn('content="A &amp; B"', page)
        self.assertIn(f'{SITE}{IMAGE_PATH}?id={ID}&amp;v=', page)
        self.assertIn(f'<link rel="canonical" href="{SITE}{POST_PATH}?id={ID}">', page)
        self.assertIn("flutter_bootstrap.js", page)

    def test_article_images_are_limited_to_public_first_party_assets(self):
        supported = f"{SITE}/assets/example.png"
        untrusted = "https://other.example/a.png"
        private = CORE_HUB.split("/functions")[0] + "/storage/v1/object/private/a.png"
        self.assertIsNone(article_image(f"![a]({untrusted}) ![a]({private})"))
        self.assertEqual(article_image(f"![a]({untrusted}) ![b]({supported})"), supported)
        page = render_shell(SHELL, Post(ID, "画像つき", "", supported))
        self.assertIn(f'property="og:image" content="{supported}"', page)
        self.assertNotIn('property="og:image:width"', page)

    def fetch_with(self, **fields):
        post = {"id": ID, "title": "見出し画像つき", "excerpt": "", **fields}
        body = json.dumps({"success": True, "post": post}).encode()
        with patch("server.urlopen", return_value=io.BytesIO(body)):
            return fetch_post(ID)

    def test_heading_image_wins_over_article_image_and_generated_card(self):
        cover = "https://cdn.example.com/cover.png?a=1&b=2"
        content_image = f"{SITE}/assets/example.png"
        content = f"![b]({content_image})"

        post = self.fetch_with(coverImageUrl=cover, coverImageAlt='夕焼けと"海"', content=content)
        self.assertEqual((post.image, post.image_alt), (cover, '夕焼けと"海"'))
        page = render_shell(SHELL, post)
        self.assertIn('property="og:image" content="https://cdn.example.com/cover.png?a=1&amp;b=2"', page)
        self.assertIn('name="twitter:image" content="https://cdn.example.com/cover.png?a=1&amp;b=2"', page)
        self.assertIn('property="og:image:alt" content="夕焼けと&quot;海&quot;"', page)
        self.assertIn('name="twitter:image:alt" content="夕焼けと&quot;海&quot;"', page)
        self.assertNotIn(content_image, page)
        self.assertNotIn(IMAGE_PATH, page)
        self.assertNotIn('property="og:image:width"', page)

        # Alt falls back to the title when the editor left it empty.
        post = self.fetch_with(coverImageUrl=cover, coverImageAlt=None)
        self.assertIn('property="og:image:alt" content="見出し画像つき"', render_shell(SHELL, post))

    def test_without_heading_image_falls_back_to_article_then_generated(self):
        content_image = f"{SITE}/assets/example.png"
        for cover in (
            None,
            "",
            "  ",
            "http://insecure.example/a.png",
            "https://bad host/a.png",
            # Stored values that pass a loose prefix check but have no usable host/port.
            "https://:443/image.png",
            "https://@/image.png",
            "https://example.com:invalid/image.png",
            "https:///image.png",
            "https://example.com/a b.png",
            "https://",
        ):
            with self.subTest(cover=cover):
                post = self.fetch_with(coverImageUrl=cover, content=f"![b]({content_image})")
                self.assertEqual((post.image, post.image_alt), (content_image, None))
                post = self.fetch_with(coverImageUrl=cover, content="本文のみ")
                self.assertIsNone(post.image)
                page = render_shell(SHELL, post)
                self.assertIn(f'{SITE}{IMAGE_PATH}?id={ID}&amp;v=', page)
                self.assertIn('property="og:image:alt" content="見出し画像つき"', page)

    def test_only_a_single_uuid_reaches_the_lookup(self):
        self.assertEqual(article_id(f"id={ID.upper()}"), ID)
        self.assertIsNone(article_id(f"id={ID}&id={OTHER}"))
        calls = []

        def missing(post_id):
            calls.append(post_id)
            return None

        code, _, body = response_for(POST_PATH, "id=invalid", missing, lambda: SHELL)
        self.assertEqual(code, 404)
        self.assertIn(b'name="robots" content="noindex"', body)
        self.assertEqual(calls, [])
        self.assertEqual(response_for(IMAGE_PATH, f"id={ID}", missing)[0], 404)
        self.assertEqual(calls, [ID])

    def test_image_is_unique_valid_png_at_social_card_size(self):
        a = render_card(Post(ID, "公開記事のタイトル", ""))
        b = render_card(Post(OTHER, "もう一つの公開記事", ""))
        self.assertNotEqual(a, b)
        for data in (a, b):
            with Image.open(io.BytesIO(data)) as image:
                self.assertEqual((image.format, image.size), ("PNG", (1200, 630)))

    def test_flaky_article_api_keeps_flutter_page_available(self):
        def unavailable(_):
            raise TimeoutError

        status, kind, body = response_for(POST_PATH, f"id={ID}", unavailable, lambda: SHELL)
        self.assertEqual(status, 200)
        self.assertTrue(kind.startswith("text/html"))
        self.assertEqual(body, SHELL.encode())
        self.assertEqual(response_for(IMAGE_PATH, f"id={ID}", unavailable)[0], 503)


class ElectionShareCardTest(unittest.TestCase):
    def test_election_aliases_keep_flutter_and_use_the_same_metadata(self):
        article_loader = Mock(side_effect=AssertionError("election routes do not load articles"))
        title = "地方議員データベース"
        description = (
            "議員名・自治体名で検索できる、全国の地方議員データ。他党との人数比較や"
            "公認予定候補の最新状況も確認できます。投稿の集計よりアプリのほうが更新が早いです。"
        )
        canonical = f"{SITE}/local-election-700"
        for path in ("/local-election-700", "/local-election"):
            with self.subTest(path=path):
                status, kind, body = response_for(path, "", article_loader, lambda: SHELL)
                page = body.decode()
                self.assertEqual((status, kind), (200, "text/html; charset=utf-8"))
                self.assertIn(f"<title>{title} | 自分株式会社</title>", page)
                self.assertIn(f'<link rel="canonical" href="{canonical}">', page)
                tags = {
                    "description": description,
                    "og:type": "website",
                    "og:url": canonical,
                    "og:title": title,
                    "og:description": description,
                    "og:image": f"{SITE}/election/share-image.png",
                    "og:image:type": "image/png",
                    "og:image:width": "1200",
                    "og:image:height": "630",
                    "twitter:title": title,
                    "twitter:description": description,
                    "twitter:card": "summary_large_image",
                    "twitter:image": f"{SITE}/election/share-image.png",
                }
                for key, value in tags.items():
                    attribute = "property" if key.startswith("og:") else "name"
                    self.assertIn(f'{attribute}="{key}" content="{value}"', page)
                self.assertEqual(page.count('property="og:image"'), 1)
                self.assertNotIn("home.png", page)
                self.assertNotIn("noindex", page)
                bootstrap = '<script src="flutter_bootstrap.js"></script>'
                self.assertIn(bootstrap, page)
                normalize = 'history.replaceState(history.state, \'\', "/local-election-700" + location.search + location.hash);'
                if path == "/local-election":
                    self.assertIn(normalize, page)
                    self.assertLess(page.index(normalize), page.index(bootstrap))
                else:
                    self.assertNotIn(normalize, page)
        article_loader.assert_not_called()

    def test_election_image_is_a_distinct_png_and_needs_no_upstream(self):
        no_upstream = Mock(side_effect=AssertionError("fixed image does not load upstream"))
        status, kind, body = response_for("/election/share-image.png", "", no_upstream, no_upstream)
        self.assertEqual((status, kind), (200, "image/png"))
        with Image.open(io.BytesIO(body)) as image:
            self.assertEqual((image.format, image.size), ("PNG", (1200, 630)))
            image.load()
        self.assertNotEqual(body, render_card(Post(ID, "地方議員データベース", "")))
        no_upstream.assert_not_called()

    def test_unknown_path_is_still_404(self):
        no_upstream = Mock(side_effect=AssertionError("unknown paths do not load upstream"))
        self.assertEqual(response_for("/election/unknown", "", no_upstream, no_upstream)[0], 404)
        no_upstream.assert_not_called()

    def test_shell_failure_uses_handler_503(self):
        handler = Mock(path="/local-election-700", command="GET", wfile=io.BytesIO())
        unavailable = Mock(side_effect=TimeoutError)
        with patch("server.response_for", side_effect=lambda path, query: response_for(
            path, query, load_shell=unavailable
        )):
            Handler.do_GET(handler)
        handler.send_response.assert_called_once_with(503)
        self.assertEqual(handler.wfile.getvalue(), b"Temporarily unavailable")


if __name__ == "__main__":
    unittest.main()
