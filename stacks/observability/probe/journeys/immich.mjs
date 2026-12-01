// Immich: log in and reach the photo timeline (ADR-0163).
// The account is a non-admin one made for this probe, with no photos of its
// own; the timeline loading is the proof, not what is in it.
export default async ({ page, env }) => {
  await page.goto("https://immich.matrix.elysium/auth/login");
  await page.locator("#email").fill(env.PROBE_IMMICH_EMAIL);
  await page.locator("#password").fill(env.PROBE_IMMICH_PASSWORD);
  await page.locator('button[type="submit"]').click();
  await page.waitForURL(/\/photos/);
};
