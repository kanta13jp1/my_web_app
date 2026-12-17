import { test, expect } from '@playwright/test';

// #6873: the advanced budget planner lives in a reusable module hosted by
// /budget-financial-planner and embedded as a section inside asset
// management. These cases assert only user-visible input/output of the
// module surface (tabs, category budgets, AI savings, simulation), never
// implementation details. Signed-out state is deterministic: no budget
// data exists, so the empty/overview states are the expected output.

test.beforeEach(async ({ page }) => {
  await page.goto('/budget-financial-planner');
  await expect(page.getByRole('tab', { name: /概要/ })).toBeVisible({
    timeout: 20000,
  });
});

test('overview tab shows the planner KPI surface and add-record action', async ({
  page,
}) => {
  await expect(page.getByRole('tab', { name: /予算/ })).toBeVisible();
  await expect(page.getByRole('tab', { name: /AI節約/ })).toBeVisible();
  await expect(page.getByRole('tab', { name: /シミュレーション/ })).toBeVisible();
  await expect(page.getByText('貯蓄率', { exact: true })).toBeVisible();
  await expect(
    page.getByRole('button', { name: '記録追加', exact: true }),
  ).toBeVisible();
});

test('budget deep link restores the category budget tab', async ({ page }) => {
  await page.goto('/budget-financial-planner?tab=budget');
  await expect(page.getByText('住居費', { exact: true })).toBeVisible({
    timeout: 20000,
  });
  await expect(page.getByText('食費', { exact: true })).toBeVisible();
  await expect(
    page.getByRole('button', { name: '予算設定' }).first(),
  ).toBeVisible();
});

test('ai savings deep link shows the advice card and simulation hides add-record', async ({
  page,
}) => {
  await page.goto('/budget-financial-planner?tab=ai-savings');
  await expect(page.getByText('AI節約アドバイス', { exact: true })).toBeVisible({
    timeout: 20000,
  });
  // No expenses recorded while signed out, so the run action stays disabled
  // with its guidance text instead of failing.
  await expect(
    page.getByText('支出データを記録してから実行してください', { exact: true }),
  ).toBeVisible();

  await page.goto('/budget-financial-planner?tab=simulation');
  await expect(page.getByText('資産形成シミュレーション', { exact: true })).toBeVisible({
    timeout: 20000,
  });
  await expect(
    page.getByRole('button', { name: '記録追加', exact: true }),
  ).toHaveCount(0);
});
