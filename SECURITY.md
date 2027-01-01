# Security policy

The current development branch is the focus for fixes during the public source
preview. There is no guaranteed backport schedule for prereleases.

## Reporting a vulnerability

Use **Security → Report a vulnerability** on this repository when available.
Otherwise contact a maintainer through an established private channel. If
you have no private channel, ask for a private contact in a general issue
without disclosing the issue type, affected component or reproduction steps.

Include the version or commit, operating system, expected permission boundary,
observed impact and a minimal reproduction using a disposable local repository.
Remove tokens, model conversations, repository names and private paths.
Do not post exploit details in issues, pull requests or public logs.

## Running the agent

Use a disposable checkout, scoped credentials and an isolated runner for
untrusted work. Review generated changes and commands before granting write
access. Evaluation checks do not isolate processes or protect secrets.
If a token may have leaked, revoke it and review access logs immediately.
