import { defineConfig, devices } from '@playwright/test';

// Dedicated config for the authenticated user journey (Issue #6938).
// Kept separate from playwright.config.ts so the sign-in flow can run
// on its own schedule with the E2E_TEST_* secrets injected, while the
// boundary and error-path tests also remain part of the default suite.
export default defineConfig({
  testDir: './test/e2e',
  testMatch: 'authenticated_journey.spec.ts',
  timeout: 120_000,
  expect: { timeout: 15_000 },
  fullyParallel: false,
  workers: 1,
  // Same policy as playwright.config.ts: production targets get CI
  // retries so a single slow load cannot fail the whole journey.
  retries: process.env.CI ? 2 : 0,
  reporter: [
    ['list'],
    ['html', { outputFolder: 'auth-journey-report/html', open: 'never' }],
    ['json', { outputFile: 'auth-journey-report/results.json' }],
  ],
  use: {
    baseURL:
      process.env.E2E_BASE_URL ?? 'https://my-web-app-b67f4.web.app',
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
  },
  projects: [
    {
      name: 'chromium',
      use: {
        ...devices['Desktop Chrome'],
        viewport: { width: 1440, height: 1000 },
      },
    },
  ],
});
