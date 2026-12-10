# Security Policy

## Supported Versions

Security fixes are applied to the latest published release on
[pub.dev](https://pub.dev/packages/tidy_imports). Please always upgrade to the
most recent version before reporting an issue.

| Version | Supported |
|---------|-----------|
| Latest release | ✅ |
| Older releases | ❌ |

## Reporting a Vulnerability

`tidy_imports` is a developer CLI tool that reads and rewrites Dart source files
and `pubspec.yaml`. If you discover a vulnerability — for example a crafted file
that causes the tool to write outside the project, execute code, or leak data —
please report it privately.

**Preferred:** Use GitHub's
[private vulnerability reporting](https://github.com/Franklyn-R-Silva/tidy_imports/security/advisories/new)
("Report a vulnerability" under the Security tab).

**Alternative:** Email the maintainer at franklyn.dev.mobile@gmail.com with:

- A description of the vulnerability and its impact
- Steps to reproduce (a minimal sample file is ideal)
- The `tidy_imports` and Dart SDK versions affected

## Response Expectations

- **Acknowledgement:** within 5 business days
- **Assessment & fix timeline:** communicated after triage
- **Disclosure:** coordinated — please give us a reasonable window to release a
  fix before any public disclosure

## How a report is handled

1. **Acknowledge** the report within 5 business days.
2. **Triage:** reproduce it, decide whether it breaks one of the
   [security requirements](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/security.md#what-you-can-expect),
   rate its severity with CVSS, and tell the reporter the result and the
   expected timeline.
3. **Fix in private,** in a GitHub security advisory's temporary private fork,
   with a regression test. The reporter is invited to review the fix.
4. **Release** a patched version through the usual tag, aiming at 60 days from
   confirmation at the latest and sooner for high severity.
5. **Disclose:** publish the advisory with a CVE, which reaches the GitHub
   Advisory Database and Dependabot alerts for everyone who depends on the
   package.
6. **Credit** the reporter in the advisory and in the CHANGELOG, unless they
   ask to stay anonymous.

A report that turns out not to be a vulnerability is answered with the reason,
and becomes an ordinary issue if it is still a bug.

## What the tool promises

What you can and cannot expect from tidy_imports in terms of security, and the
assurance case behind it, are in
[docs/security.md](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/security.md).

## Verifying a release

Every version published after 2.11.0 is signed. The workflow that uploads it
to pub.dev also records a
[SLSA provenance attestation](https://docs.github.com/actions/security-for-github-actions/using-artifact-attestations)
for the exact archive pub.dev serves, signed through
[Sigstore](https://www.sigstore.dev/) with a short-lived key that never leaves
the CI run. No signing key is stored anywhere; the GitHub CLI fetches the
Sigstore roots it checks against.

```sh
version=3.1.0
curl -fsSLO "https://pub.dev/api/archives/tidy_imports-$version.tar.gz"
gh attestation verify "tidy_imports-$version.tar.gz" \
  --repo Franklyn-R-Silva/tidy_imports \
  --signer-workflow Franklyn-R-Silva/tidy_imports/.github/workflows/publish.yml
```

A pass means the archive was published by this repository's `publish.yml`
from a version tag. `dart pub get` checks every archive it downloads against
the `sha256` in your `pubspec.lock`, so that hash and
`sha256sum tidy_imports-$version.tar.gz` should match too.

Thank you for helping keep the Dart community safe.
