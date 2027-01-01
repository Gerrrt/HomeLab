- **The security alert path is proven to the phone, on both networks.** A
  synthetic critical `category=security` page was seen under the in-house
  security topic on Wi-Fi, and a second under the ntfy.sh one with Wi-Fi off,
  each within 40 seconds of being sent. The daily Watchdog was on the in-house
  alerts topic and no other. This is the half of step 8 the #136 cutover did
  not run ([#2352](https://github.com/Gerrrt/HomeLab/issues/2352), audit
  finding F0476). The times are in
  [`verify-the-alert-path.md`](../runbooks/verify-the-alert-path.md#cutting-over-to-the-in-house-ntfy),
  whose step 8 now gives the security commands in full.
  - Preparing it showed that `HostCredentialTouched`, a critical on the same
    channel, pages every night for the estate's own backup jobs. That is
    [#2582](https://github.com/Gerrrt/HomeLab/issues/2582).
