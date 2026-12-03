// Home Assistant: log in and reach a dashboard (ADR-0163).
// The account is a non-admin user made for this probe.
//
// The login form is web components in open shadow DOM. Their inner inputs do
// not reliably carry name="username" across versions, and the first run on
// 2026-12-03 timed out on exactly those locators, so the username is found by
// its label, which Playwright resolves through the shadow roots. The password
// is found by its input type: its label, matched the same way, also matched
// the field's show-password button (a strict-mode violation, the second run
// that day). Logged in means the page has left /auth/: the dashboard it lands
// on (/lovelace/0, /home, or one the user picked) varies by version and by
// user. If it never leaves, the failure names the path, never the query, which
// carries the login flow's state.
export default async ({ page, env }) => {
  await page.goto("https://homeassistant.matrix.elysium/");
  await page.getByLabel(/username/i).fill(env.PROBE_HA_USER);
  await page.locator('input[type="password"]').fill(env.PROBE_HA_PASSWORD);
  await page.getByRole("button", { name: /log in/i }).click();
  try {
    await page.waitForURL((url) => !url.pathname.startsWith("/auth/"));
  } catch (err) {
    // Only a timeout means login went elsewhere; a closed page or browser
    // keeps its own message.
    if (err?.name !== "TimeoutError") throw err;
    throw new Error(`login did not leave /auth/; the page is at ${new URL(page.url()).pathname}`, { cause: err });
  }
  await page.locator("home-assistant").waitFor();
};
