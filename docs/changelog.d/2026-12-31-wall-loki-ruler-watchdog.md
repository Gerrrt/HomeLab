- **The wall no longer lists `unknown · LokiRulerWatchdog` as something that
  needs you.** That alert fires all the time on purpose, to prove that Loki's
  rules are running, and Alertmanager sends it nowhere. The wall reads
  Alertmanager's list for the Loki ruler's alerts, and left out only `info`
  and `Watchdog`, so this one counted as a fault and the wall could never say
  "All quiet". `wall.js` now leaves out every `none` alert from that list.
  - Alertmanager's copy of `Watchdog` goes with it. It could stay for a few
    minutes after Prometheus stopped evaluating its rules, and hid that.
  - Glance and the kingdom map count only `warning` and `critical`, so they
    never showed it. If the Loki ruler does stop, `LokiRulerSilent` still says
    so, on the wall too.
