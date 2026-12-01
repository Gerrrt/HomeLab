// Home Assistant: log in and reach the default dashboard (ADR-0163).
// The account is a non-admin user made for this probe. The login form is in
// open shadow DOM, which Playwright's CSS locators pierce.
export default async ({ page, env }) => {
  await page.goto("https://homeassistant.matrix.elysium/");
  await page.locator('input[name="username"]').fill(env.PROBE_HA_USER);
  await page.locator('input[name="password"]').fill(env.PROBE_HA_PASSWORD);
  await page.getByRole("button", { name: /log in/i }).click();
  await page.waitForURL(/\/lovelace/);
};
