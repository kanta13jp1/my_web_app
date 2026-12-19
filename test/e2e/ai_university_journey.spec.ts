import { expect, test } from '@playwright/test';

// AI University enrollment journey E2E (Issue #6965, split from #6778).
//
// The journey a new learner takes, expressed only through the public
// HTTP/HTML surface (implementation-detail independent):
//  1. Open the AI University top page and see what can be learned.
//  2. Read the first-learning 3 steps on /gemini-university and find
//     the starting link for the OpenAI materials.
//  3. Follow that starting link to /gemini-university?tab=openai and
//     confirm the learning page loads in a real browser.
//
// The asserted strings are the route contract markers of
// web/seo/public-routes.json (also verified at deploy time by
// scripts/production_journey_probe.py), so they describe the
// user-visible offer, not Flutter internals. No credentials or
// repository secrets are required: the whole journey is public.

test.describe('AI University enrollment journey', () => {
  test('AI University top exposes the curriculum outline', async ({
    request,
  }) => {
    const response = await request.get('/ai-university');
    expect(response.ok()).toBeTruthy();

    const html = await response.text();
    expect(html).toContain('id="seo-shell"');
    expect(html).toContain('AI大学 — 無料でAIを体系的に学ぶ');
    expect(html).toContain('200社以上のAIプロバイダーを体系的に解説');
    expect(html).toContain('クイズ・ランキング・バッジで継続を仕組み化');
    expect(html).toContain('無料で始められます');
  });

  test('first learning steps and the OpenAI starting link are offered', async ({
    request,
  }) => {
    const response = await request.get('/gemini-university');
    expect(response.ok()).toBeTruthy();

    const html = await response.text();
    expect(html).toContain('id="seo-shell"');
    expect(html).toContain('最初の学習を3ステップで始める');
    expect(html).toContain('プロバイダーを検索する');
    expect(html).toContain('教材を1つ開いて要点を読む');
    expect(html).toContain('クイズを1問完了して理解を確認する');
    expect(html).toMatch(
      /<a\b(?=[^>]*\bhref="\/gemini-university\?tab=openai")[^>]*>OpenAIの教材から始める<\/a>/,
    );
  });

  test('following the starting link opens the OpenAI learning page', async ({
    page,
    request,
  }) => {
    const linked = await request.get('/gemini-university?tab=openai');
    expect(linked.ok()).toBeTruthy();
    const linkedHtml = await linked.text();
    expect(linkedHtml).toContain('id="seo-shell"');

    const response = await page.goto('/gemini-university?tab=openai', {
      waitUntil: 'domcontentloaded',
    });
    expect(
      response?.ok(),
      '/gemini-university?tab=openai should return HTTP 2xx/3xx',
    ).toBe(true);
    expect(page.url()).toContain('tab=openai');

    const hasVisibleContent = await page.evaluate(() => {
      const textLength = (document.body.innerText || '').trim().length;
      const hasSeoShell = document.querySelector('#seo-shell') != null;
      const hasFlutterHost =
        document.querySelector('flt-glass-pane') != null ||
        document.querySelector('flutter-view') != null;
      return textLength > 80 || hasSeoShell || hasFlutterHost;
    });
    expect(hasVisibleContent).toBe(true);
  });
});
