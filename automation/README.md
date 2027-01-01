# Private GitHub App review worker

An optional local operator process. This worker is independent of the interactive client. Run it under a dedicated OS account on a trusted host with Dart 3.13+, system SQLite, OpenSSL and a local Ollama model. Do not use cloud-backed models for confidential projects. No model tools, shell commands from the payload, checkout or execution of PR code are involved.

## Private pilot

1. Configure a private test GitHub App with read-only Issues and Pull requests. Subscribe to Issues and Pull request events. Enable webhooks, JSON payloads, TLS verification and a unique high-entropy secret. Set the webhook URL on your HTTPS reverse proxy to /webhook. Route to 127.0.0.1:8787 on the same host. Apply rate limits, a 2 MB body limit and a request deadline at the proxy. Do not log request bodies.
2. Install only on disposable test repositories. Set DAI_APP_CLIENT_ID, DAI_APP_KEY_FILE (absolute path to the restricted PEM outside the checkout), DAI_WEBHOOK_SECRET (at least 32 characters) and DAI_REPOSITORIES (comma-separated exact owner/repo names). Optional DAI_PORT and OLLAMA_MODEL. Supply configuration from a secret manager, never in the repository. Keep the service environment separate from MCP and CLI processes.
3. In this directory run the following under a restrictive umask.

       umask 077
       dart pub get
       dart worker.dart serve

4. Open an issue or non-draft PR. In another terminal under the same account use the local queue.

       dart worker.dart list
       dart worker.dart show 1
       dart worker.dart retry 1
       dart worker.dart purge 1

The receiver authenticates the original bytes with HMAC-SHA256. Duplicate repository, installation, item and revision combinations are ignored. The worker requests a repository-scoped installation token and checks the current revision. Analysis uses the first 4,000 body characters and at most 18,000 patch characters from the first 30 files. Some sensitive paths are skipped. This filter cannot detect all secrets. Drafts are partial observations, never a merge decision.

## Optional human-approved posting

Only if posting is required, grant Issues write for issue comments or Pull requests write for PR reviews, then approve the updated permissions on the test installation. Run dart worker.dart publish 1 from an interactive terminal. Inspect the exact repository, endpoint and Markdown for errors, private content, mentions, untrusted links and suggested changes. Type the displayed confirmation only if appropriate. This posts a comment or a COMMENT review, never a merge, approval or direct edit. Suggestions target a single added line.

Queue metadata and draft text remain unencrypted in ~/.dai/review.sqlite until purged. Each new revision creates a new entry. Only failed jobs can be retried. After a crash, stop the worker and inspect any running records before manually recovering the queue. An ambiguous post remains in sending to prevent duplicate comments. Check GitHub before taking further action. Purging removes logical records, not backups or existing GitHub comments. Use one process and an encrypted disposable volume for a pilot.

## Checks

    dart analyze
    dart check_review.dart
    dart check_queue.dart
    dart check_publish.dart

The tests use local HTTP and mock APIs. Before production, verify real signed delivery, key rotation, revoked access, edited issues, updated heads, rate limits and data retention with a private test installation.
