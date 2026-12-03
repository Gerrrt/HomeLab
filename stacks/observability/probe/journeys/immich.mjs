// Immich: log in and reach the photo timeline (ADR-0163).
// The account is a non-admin one made for this probe, with no photos of its
// own; the timeline loading is the proof, not what is in it.
//
// If login lands anywhere but /photos, the failure names the path. The first
// run on 2026-12-03 timed out on the timeline with no clue where it had gone:
// a new account can be sent first to /auth/change-password (the "require a
// password change" box on Create user) or to a first-login onboarding page,
// and the probe cannot get past either without a person. Only the path is
// shown, never the query, which can carry a token.
export default async ({ page, env }) => {
  await page.goto("https://immich.matrix.elysium/auth/login");
  await page.locator("#email").fill(env.PROBE_IMMICH_USER);
  await page.locator("#password").fill(env.PROBE_IMMICH_PASSWORD);
  await page.locator('button[type="submit"]').click();
  try {
    await page.waitForURL(/\/photos/);
  } catch (err) {
    // Only a timeout means login went elsewhere; a closed page or browser
    // keeps its own message.
    if (err?.name !== "TimeoutError") throw err;
    throw new Error(`login did not reach /photos; the page is at ${new URL(page.url()).pathname}`, { cause: err });
  }
};
