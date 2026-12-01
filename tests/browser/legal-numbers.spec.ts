import { test, expect } from './fixtures';

// The code of conduct in the Terms is numbered 1 to 21 across its headings, and refers to rules by number (release 1).
test('the code of conduct keeps its rule numbers across headings', async ({ page }) => {
  await page.goto('/terms');
  const list = page.locator('ol', { hasText: 'No private contact outside Tutorlage' });
  await expect(list).toHaveAttribute('start', '5', { timeout: 15_000 });
  await expect(page.locator('ol', { hasText: 'Anyone who reports a concern in good faith' })).toHaveAttribute('start', '20');
});
