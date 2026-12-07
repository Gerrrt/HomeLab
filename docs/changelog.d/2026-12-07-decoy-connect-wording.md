- **Correction to the 2026-12-06 entry "A decoy answers on the management
  segment".** It said any connection to the decoy raises `DecoyTouched`. Only
  the telnet (23), SSH (2222) and MySQL (3306) decoys log a bare TCP connect.
  FTP, the web login, MSSQL and the rest log only once a visitor sends a
  login or a request, so `nc -zv` on port 21 raised no alert on 2026-12-07.
  The rule is unchanged. The architecture table, the compose and rule
  comments now say so, the DecoyTouched runbook section has a test for each
  kind, and `opencanary.conf` drops `mssql.log_tcp_connection`, which
  OpenCanary 0.9.10's MSSQL decoy never reads.
