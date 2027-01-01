# VEX statements

An OpenVEX document here tells the weekly CVE scan that one pinned image, at
one digest, is **not affected** by one finding in one package, and why. The
scan then lists the finding under *Not affected (VEX)* in its issue, with the
reason quoted in the job summary, instead of counting it as fixable. When every
finding of an image is covered, the image leaves the issue as a clean one does
([ADR-0186](../docs/adr/0186-answer-cve-findings-that-do-not-apply-with-vex.md)).

This is not an ignore list. `scripts/check_vex.py` holds every statement to
these rules, and CI fails a document that breaks one:

- `status` is `not_affected`. Nothing else belongs here; a fix is a bump.
- `justification` is one of OpenVEX's five, and `impact_statement` says why
  in a sentence a reviewer can check.
- Each product is one image digest, `pkg:oci/<name>@sha256%3A<digest>`, where
  `<name>` is the last part of the repository, and names the package as a
  purl subcomponent. A bump changes the digest, so the statement stops
  applying and the finding comes back.
- A statement older than 180 days is not applied: re-examine it and re-date
  it, or delete it. A statement whose digest is no longer pinned is not applied
  either. Both only warn, and the scan shows the finding again.

## Writing one

1. Read the finding in the scan's issue, and establish that it does not
   apply to this image as it runs here: the vulnerable file is absent, never
   executed, or not reachable by an attacker. "Not exposed to the internet" is
   not a justification on its own.
2. Write `vex/<repository-last-part>.openvex.json` (one file per image is the
   convention; several statements can share it):

   ```json
   {
     "@context": "https://openvex.dev/ns/v0.2.0",
     "@id": "https://github.com/Gerrrt/HomeLab/tree/main/vex/adguardhome",
     "author": "Gerrrt",
     "timestamp": "2026-12-06T00:00:00Z",
     "version": 1,
     "statements": [
       {
         "vulnerability": {"name": "CVE-2026-00000"},
         "products": [
           {
             "@id": "pkg:oci/adguardhome@sha256%3A<digest from compose.yaml>",
             "subcomponents": [{"@id": "pkg:apk/alpine/busybox"}]
           }
         ],
         "status": "not_affected",
         "justification": "vulnerable_code_not_present",
         "impact_statement": "What was checked, and what it showed."
       }
     ]
   }
   ```

3. Run `make check-vex`, and open a pull request. The next scan applies it.
