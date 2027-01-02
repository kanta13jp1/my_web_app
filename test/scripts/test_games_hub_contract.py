import pathlib, re, unittest
ROOT = pathlib.Path(__file__).resolve().parents[2]
LOCAL = pathlib.Path(__file__).with_name("index.html")
PATH = ROOT / "web/games/index.html"
HTML = (PATH if PATH.exists() else LOCAL).read_text(encoding="utf-8")
class GamesHubContract(unittest.TestCase):
    def test_title(self): self.assertIn("ゲームまとめ", HTML)
    def test_other_games_links(self):
        for href in ["/focus-capture","/daily-number-game","/typing-game","/conveni-store","/sea-shelter","/echo-pump","/virtual-pet","/shop"]:
            self.assertIn(f'href="{href}"', HTML)
    def test_daily_games_kept(self):
        self.assertEqual(len(re.findall(r'slug: "', HTML)), 17)
        self.assertIn('id="gameList"', HTML); self.assertIn('id="overallBody"', HTML)
    def test_top_link(self): self.assertIn('href="/"', HTML)
if __name__ == "__main__": unittest.main()
