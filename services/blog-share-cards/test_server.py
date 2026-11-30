import io
import unittest

from PIL import Image
from server import CORE_HUB, IMAGE_PATH, POST_PATH, SITE, Post, article_id, article_image, render_card, render_shell, response_for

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


if __name__ == "__main__":
    unittest.main()