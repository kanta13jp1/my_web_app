import { expect, test, type Page } from '@playwright/test';

// Authenticated user journey E2E (Issue #6938, split from #6751).
//
// Three layers, in increasing order of required setup:
//  1. Auth boundary (no credentials): a signed-out visitor who opens an
//     authenticated page is told sign-in is required and can reach /login.
//  2. Error path (no credentials): the password form really posts to
//     Supabase Auth; wrong credentials are rejected with the app's own
//     error message and the visitor stays signed out.
//  3. Happy path (credentials required): when E2E_TEST_EMAIL and
//     E2E_TEST_PASSWORD are set (GitHub repository secrets holding a
//     dedicated test account), the full email/password sign-in runs
//     through the real UI, an authenticated page opens without the
//     sign-in-required notice, and the session survives a reload.
//     Without the secrets this test is skipped — never faked.
//
// The interaction pattern (semantics opt-in, Flutter field filling, the
// /auth/v1/token response wait) mirrors the repository's proven
// production QA script, scripts/reading-production-qa.mjs.

const testEmail = process.env.E2E_TEST_EMAIL ?? '';
const testPassword = process.env.E2E_TEST_PASSWORD ?? '';
const hasTestAccount = testEmail.length > 0 && testPassword.length > 0;

// Flutter Web only builds the semantics tree after the placeholder is
// activated; without this the role locators below see an empty tree.
async function enableSemantics(page: Page) {
  const placeholder = page.locator('flt-semantics-placeholder').first();
  await placeholder
    .waitFor({ state: 'attached', timeout: 15_000 })
    .catch(() => {});
  if (await placeholder.count()) {
    await placeholder.evaluate((element) => element.click());
  }
}

// DOM focus precedes Flutter's semantics update that connects text
// editing, so give two frames after focusing and after filling.
async function afterFlutterFrames(page: Page) {
  await page.evaluate(
    () =>
      new Promise<void>((resolve) => {
        requestAnimationFrame(() =>
          requestAnimationFrame(() => resolve()),
        );
      }),
  );
}

async function fillEmail(page: Page, value: string) {
  // Exact name: a merged semantics group elsewhere on the landing page
  // contains メールアドレス as a substring, so a regex name matches two
  // textboxes. The real field's accessible name is exactly メールアドレス.
  const input = page.getByRole('textbox', {
    name: 'メールアドレス',
    exact: true,
  });
  await expect(input).toHaveCount(1);
  await input.focus();
  await afterFlutterFrames(page);
  await input.fill(value);
  await afterFlutterFrames(page);
  await expect(input).toHaveValue(value);
}

async function fillPassword(page: Page, value: string) {
  const input = page.locator('input[type="password"]');
  await expect(input).toHaveCount(1);
  await input.focus();
  await afterFlutterFrames(page);
  await input.fill(value);
  await afterFlutterFrames(page);
  await expect(input).toHaveValue(value);
}

// Opens /login in password sign-in mode, following the exact steps the
// production QA script uses: switch the account-operation segmented
// control to ログイン, reveal the password field if it is collapsed,
// and wait until the submit button is visible.
async function openPasswordLogin(page: Page) {
  await page.goto('/login');
  await enableSemantics(page);
  await page
    .getByRole('button', { name: 'ログイン', exact: true })
    .first()
    .evaluate((element) => element.click());
  await enableSemantics(page);
  if ((await page.locator('input[type="password"]').count()) === 0) {
    await page
      .getByRole('button', { name: 'パスワードを使う', exact: true })
      .click();
  }
  await expect(
    page.getByRole('button', { name: 'メールでログイン', exact: true }),
  ).toBeVisible();
}

function tokenResponse(page: Page) {
  return page.waitForResponse(
    (response) =>
      response.url().includes('/auth/v1/token') &&
      response.request().method() === 'POST',
    { timeout: 30_000 },
  );
}

test.describe('authenticated user journey', () => {
  test('signed-out visitor is stopped at the auth boundary of the reading list', async ({
    page,
  }) => {
    await page.goto('/reading-list');
    await enableSemantics(page);

    await expect(
      page.getByText('目録は閲覧できます。記録にはログインが必要です。', {
        exact: true,
      }),
    ).toBeVisible();

    await page
      .getByRole('button', { name: 'ログイン', exact: true })
      .first()
      .click();
    await expect(page).toHaveURL(/\/login/);
    await enableSemantics(page);
    await expect(
      page.getByRole('textbox', { name: /メールアドレス/ }).first(),
    ).toBeVisible();
  });

  test('password sign-in rejects wrong credentials and stays signed out', async ({
    page,
  }) => {
    await openPasswordLogin(page);
    await fillEmail(page, 'e2e-auth-journey@example.com');
    await fillPassword(page, 'wrong-password-e2e-6938');

    const responsePromise = tokenResponse(page);
    await page
      .getByRole('button', { name: 'メールでログイン', exact: true })
      .click();
    const response = await responsePromise;
    expect(response.status()).toBeGreaterThanOrEqual(400);

    // invalid_credentials maps to the mismatch message; a rate-limited
    // run maps to the retry message. Either proves the rejection path.
    await expect(
      page
        .getByText(
          /メールアドレスかパスワードが一致していません|試行回数が多すぎます/,
        )
        .first(),
    ).toBeVisible();
    // Still signed out: the sign-in form remains on screen.
    await expect(
      page.getByRole('button', { name: 'メールでログイン', exact: true }),
    ).toBeVisible();
  });

  test('signed-in user opens an authenticated page and the session survives reload', async ({
    page,
  }) => {
    test.skip(
      !hasTestAccount,
      'E2E_TEST_EMAIL / E2E_TEST_PASSWORD secrets are not set; ' +
        'the signed-in journey needs a dedicated test account.',
    );

    await openPasswordLogin(page);
    await fillEmail(page, testEmail);
    await fillPassword(page, testPassword);

    const responsePromise = tokenResponse(page);
    await page
      .getByRole('button', { name: 'メールでログイン', exact: true })
      .click();
    const response = await responsePromise;
    expect(response.status()).toBe(200);
    // Let supabase_flutter persist the session before navigating.
    await page.waitForTimeout(1_500);

    await page.goto('/reading-list');
    await enableSemantics(page);
    await expect(
      page.getByText('哲学書の読書管理', { exact: true }),
    ).toBeVisible();
    await expect(
      page.getByText('記録にはログインが必要です', { exact: true }),
    ).toHaveCount(0);
    await expect(
      page.getByText('目録は閲覧できます。記録にはログインが必要です。', {
        exact: true,
      }),
    ).toHaveCount(0);

    await page.reload();
    await enableSemantics(page);
    await expect(
      page.getByText('哲学書の読書管理', { exact: true }),
    ).toBeVisible();
    await expect(
      page.getByText('記録にはログインが必要です', { exact: true }),
    ).toHaveCount(0);

    // The signed-in root no longer presents the sign-in form.
    await page.goto('/');
    await enableSemantics(page);
    await expect(
      page.getByRole('button', { name: 'メールでログイン', exact: true }),
    ).toHaveCount(0);
  });
});
