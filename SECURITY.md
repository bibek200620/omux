# Security policy

## Report a vulnerability

Use [Report a vulnerability](https://github.com/bibek200620/omux/security/advisories/new) to contact the maintainers privately. Use [GitHub Issues](https://github.com/bibek200620/omux/issues) for ordinary bugs and feature requests.

Include the Omux version or commit, platform, affected component, conditions required, and the impact you observed. Share a minimal reproduction in a test workspace you control. Remove tokens, pairing links, account details, and private terminal output from logs and attachments.

Please give maintainers time to investigate and coordinate disclosure before publishing details.

## Scope

Report issues in the macOS app, the Android or iOS companion in this repository, pairing and remote input, the local control socket, or the Supabase integration. Maintainers review the current code on `main` and the [latest published preview](https://github.com/bibek200620/omux/releases). If you encountered the issue in an older build, include its version and whether you can reproduce it in a current build.

Mobile Access can expose terminal output and accept commands from paired devices. Share pairing credentials only with people you trust and turn off sharing to revoke that session. Report vulnerabilities in external services to the relevant provider.

## Release integrity

Each preview includes SHA-256 checksums for its binaries. The preview archives use an ad-hoc signature on macOS and a debug signature on Android. See the individual release notes for the platforms and signing status of each download.
