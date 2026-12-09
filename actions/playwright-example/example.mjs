// DevDeck Playwright action stub. stdout/stderr stream into the app's log; exit code = run result.
// Cancel sends SIGTERM to the whole process group, which also takes down the browser.
import { chromium } from 'playwright';

const url = process.env.TARGET_URL ?? 'https://example.com';
const headless = process.env.HEADLESS !== '0';

const browser = await chromium.launch({ headless });
try {
  const page = await browser.newPage();
  console.log(`Opening ${url} (headless=${headless})`);
  await page.goto(url, { waitUntil: 'domcontentloaded' });
  console.log(`Title: ${await page.title()}`);
  // Your steps here: page.fill(...), page.click(...), page.screenshot({ path: 'shot.png' }) ...
  if (!headless) await page.waitForTimeout(3000);
} finally {
  await browser.close();
}
