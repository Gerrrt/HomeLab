// Paperless-ngx: log in and reach the dashboard (ADR-0163).
// The account is a non-admin one made for this probe, with no documents
// shared to it. Paperless's login form names the user field `login` (allauth)
// on current releases and `username` on older ones; either is accepted.
export default async ({ page, env }) => {
  await page.goto("https://paperless.matrix.elysium/accounts/login/");
  await page.locator('input[name="login"], input[name="username"]').first().fill(env.PROBE_PAPERLESS_USER);
  await page.locator('input[name="password"]').fill(env.PROBE_PAPERLESS_PASSWORD);
  await page.locator('button[type="submit"]').first().click();
  await page.waitForURL(/\/dashboard/);
};
