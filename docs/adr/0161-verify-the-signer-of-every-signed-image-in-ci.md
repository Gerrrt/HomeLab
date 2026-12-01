# ADR-0161: Verify the signer of every signed image in CI, on its pinned digest

**Status:** Accepted · 2026-12

## Context

Every image the estate runs is pinned by tag and digest in a `compose.yaml`
([ADR-0147](0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md) covers the one
Dockerfile). Dependabot and `digests.yml` keep the pins current, and
`cve-scan.yml` reads what is in them. A digest proves the bytes have not
changed since the pin was written. It does not prove who built them.

That gap is the one supply-chain attacks use. In March 2026 an attacker
force-pushed almost every version tag of `aquasecurity/trivy-action` to a
credential stealer, and then published `aquasec/trivy` images to Docker Hub.
An image published that way gets a digest, and a pin bump would carry it
like any other. Docker Content Trust, the older answer, is gone: Docker's
Notary v1 service shuts down on 2026-12-08, and the Docker CLI no longer has
it.

Some publishers sign their images with Sigstore. They use a short-lived
certificate issued to the GitHub Actions workflow that built the image, and
record the signature in Rekor's public transparency log. Of the 55 image
repositories pinned on 2026-12-01, six were signed:

- five keylessly: OpenTofu, step-ca, Vaultwarden, Trivy and BloodHound. The
  first two use cosign's older signature tags; the other three use Sigstore
  bundles attached as OCI referrers;
- Stirling-PDF with a key, which it does not publish beside the image.

The rest are not signed.

The outside gap analysis recorded in the changelog on 2026-11-30 proposed
running `cosign verify` against an allowlist in `converge`, before
`make up`.

## Decision

**`stacks/image-signers.yaml` names each keylessly signed image and the
workflow identity that signs it. `scripts/verify_image_signatures.py` runs
`cosign verify` on every digest a `compose.yaml` pins for those images.
CI runs it inside the required *Validate configs* check, and no host runs
it.**

- **Identity, not just a signature.** Each entry names three things the
  certificate must carry:
  - the subject, as an anchored regular expression: the publisher's release
    workflow;
  - the repository whose run called it. step-ca and BloodHound sign from
    reusable workflows, which any repository can call, so the subject alone
    would pass an image built by a stranger who called the same workflow;
  - the ref that run was on, built from the pinned tag (`refs/tags/v{tag}`,
    or OpenTofu's release branch `refs/heads/v{major}.{minor}`). A signature
    on another release does not pass for this one.

  `--check` fails an unanchored subject, one containing `.*`, a repository
  that is not `owner/name`, a ref with no placeholder, and an entry no
  compose file pins any more. Compose files are parsed, so every way of
  writing `image:` is read.
- **It proves it can fail, for the right reason.** After the real checks,
  the run verifies one image as if a foreign repository had called the
  workflow. It fails unless cosign refuses that as an identity mismatch. A
  rate limit or an outage proves nothing, so either one fails the run.
- **In CI, not in `converge`.** A digest is the hash of the image's content,
  so a signature verified for the digest is a signature on the bytes `make
  up` pulls, whenever it pulls them. `converge` deploys only a `main` tip
  that GitHub signed and that passed CI
  ([ADR-0021](0021-converge-on-a-timer-instead-of-deploying-over-ssh.md), #833). So verifying on
  the pull request covers the deploy, with no cosign on `prometheus` or
  `trinity` and no change to `converge.sh`.
- **cosign comes from `sigstore/cosign-installer`**, pinned to a commit like
  every action here, and kept current by Dependabot.
- **In the controls catalogue** this is `SUP-04`, proven by *Validate
  configs*.

## Alternatives considered

- **`cosign verify` in `converge.sh` before `make up`.** Declined. It checks
  the same digests again with no new information, and it adds cosign to two
  hosts plus a network dependency on Sigstore to every deploy. If Sigstore
  were down, deploys would stop.
- **A policy engine (Kyverno, Connaisseur).** Declined. Both admit images to
  Kubernetes, and this estate runs Compose.
- **Requiring every image to be signed.** Not possible: 49 of the 55
  publishers do not sign. An image that starts to be signed is added by hand.
- **Stirling-PDF by key.** Not done. Verifying a key signature needs the
  publisher's public key from a source other than the registry that serves
  the image, and none was found. It stays unverified, and is named here so
  that the gap is visible.

## Consequences

- A Dependabot bump of a signed image to a digest its publisher did not sign
  fails *Validate configs*, and so cannot merge.
- A publisher that moves its release workflow, or renames its signing
  identity, also fails the check. The fix is a reviewed edit to
  `image-signers.yaml`. That is the point: a signer change is something a
  person reads.
- CI now needs Sigstore's TUF repository and Rekor, and Docker Hub's rate
  limit applies to the signature reads. The script retries a fault and does
  not retry a wrong signer.
- It covers five of 55 image repositories. The other 50 are no worse off
  than before.
