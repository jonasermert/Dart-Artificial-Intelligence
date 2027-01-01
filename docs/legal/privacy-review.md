# Private pilot · data and permission review

The pilot is intended for trusted test projects. This inventory documents implementation decisions. It is not a public privacy policy or legal approval.

| Mode | Data path | Permission and retention |
|---|---|---|
| Local chat | Prompt and model replies to the selected Ollama endpoint | No project by default. Local models recommended. Named sessions persist plaintext in SQLite. |
| Cloud adapters | Prompt, history, file excerpts, tool outputs and instructions | Explicit selection and per-request consent. Provider retention depends on the account contract. |
| GitHub App client | Device code, short-lived process token, accessible repo names, titles | Metadata, Issues and PRs read. No private key in desktop or CLI. GitHub authorization survives process exit. |
| Review service | Authenticated repository events, diff excerpts, local Ollama, queued draft | Dedicated installation, allowlist and separate secret. Write rights only for optional confirmed posts. |
| MCP and skills | Selected project roots, tool arguments and results | External programs can access the host and inherited environment. Review code and isolate credentials. |
| Optional services | Search terms to Brave, status commands to an SSH host, repository metadata via gh | Explicit opt-in. Tool and terminal logs can outlive the session. |
| Private site | Static assets, no embedded trackers | Hosting logs depend on the selected operator. No production host configured. |

Before each pilot use a dedicated account, least privileges, synthetic data and encrypted storage. Do not mix service credentials with interactive sessions. Redact logs, protect backups and verify access removal on GitHub. Do not run external tools on untrusted project code.

## Deletion drill

- Clear a named session using /reset. Old JSON copies under ~/.dai/sessions, job results and exported files require separate deletion.
- Remove scheduled prompts with dai jobs remove NAME. Stop the worker and close clients before deleting local database files. Account for sandbox containers and backups.
- Review queue entries with dart worker.dart list and purge eligible records. Published comments must be handled separately on GitHub. Rotate app secrets and revoke user authorizations or installations independently.
- For a hosted pilot, designate a responsible operator, determine legal basis, retention and deletion windows, processors, locations, user rights and incident response. Review these decisions before real users are onboarded.

## Manual release process

Run sh tool/verify.sh, sh test/packaging/test_gh.sh and sh tool/package.sh from the repository root with Flutter, Git, Dart, SQLite, gh and a checksum utility. The workflow is manual, requires a private repository and creates temporary Actions artifacts only. Artifacts contain unsigned native binaries. Verify their hashes after download. Check organizational permissions, dependencies and action revisions, regenerate lockfile hashes using the trusted registry, test upgrades on actual targets and sign artifacts before production distribution. A checksum alone does not establish provenance.
