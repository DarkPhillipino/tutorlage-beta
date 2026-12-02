import { mkdirSync, writeFileSync } from 'node:fs';
import { test, expect } from './fixtures';
import { walkWorld, TERMS_NOTICES } from './walk-world';
import { STEPS } from './desktop-steps';
import { measureLayout } from './desktop-measure';

// THE WALK (PM line 151, 2 Dec 2026): every signed-in screen of a learner, a parent and a tutor, looked at on the CEO's window (1280 x 585), a big screen (1920 x 1080)
// and the two phone sizes. Only runs when WALK_SHOTS=<folder> is set: it saves a picture of the first screen (what the person sees without scrolling) and of the
// whole page for every screen, and writes the measurements to <folder>/walk.json. The database is MOCKED; the people are made up.
const SHOTS = process.env.WALK_SHOTS;
const SIZES = [[1280, 585], [1920, 1080], [360, 640], [390, 750]] as const;

test.describe('walk', () => {
  test.skip(!SHOTS, 'set WALK_SHOTS=<folder> to take the pictures');
  for (const step of STEPS) {
    test(step.name, async ({ page, browserName }) => {
      test.skip(browserName !== 'chromium', 'pictures are taken once, in chromium');
      mkdirSync(SHOTS!, { recursive: true });
      const found: Record<string, unknown> = {};
      for (const [w, h] of SIZES) {
        await page.setViewportSize({ width: w, height: h });
        await walkWorld(page, step.role, { notices: TERMS_NOTICES, tutorPage: step.tutorPage, switches: step.switches, requestPrice: step.requestPrice });
        try {
          await step.go(page);
        } catch (e) {
          found[`${w}x${h}`] = { failed: String(e).slice(0, 200) };
          continue;
        }
        await page.evaluate(() => window.scrollTo(0, 0));
        const label = `${step.name}-${w}x${h}`;
        await page.screenshot({ path: `${SHOTS}/${label}.png` });
        await page.screenshot({ path: `${SHOTS}/${label}-full.png`, fullPage: true });
        found[`${w}x${h}`] = await measureLayout(page);
        await page.unrouteAll({ behavior: 'ignoreErrors' });
      }
      writeFileSync(`${SHOTS}/walk-${step.name}.json`, JSON.stringify(found, null, 2));
      expect(true).toBe(true);
    });
  }
});
