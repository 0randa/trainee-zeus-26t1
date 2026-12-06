import { expect, type Page } from '@playwright/test';

export async function joinWizard(page: Page, nickname: string, opts: { create: true } | { join: string }) {
  await page.goto('/');
  await page.getByRole('textbox', { name: 'Your nickname' }).fill(nickname);
  await page.getByRole('button', { name: /Continue/ }).click();
  if ('create' in opts) {
    await page.getByRole('button', { name: /Create room/ }).click();
  } else {
    await page.getByRole('button', { name: /Join with code/ }).click();
    const dialog = page.getByRole('dialog', { name: 'Join with code' });
    await dialog.getByRole('textbox').fill(opts.join);
    await dialog.getByRole('button', { name: 'Join', exact: true }).click();
  }
  await expect(page).toHaveURL(/\/waiting-room\/[A-Z0-9]{6}$/);
}
