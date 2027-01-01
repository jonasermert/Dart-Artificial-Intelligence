# Verify an evaluation

Start from a fresh checkout. Run these checks with the Dart SDK and Git.

```sh
dart test/eval_check.dart
dart test/eval_transport_check.dart --sdk-only
dart test/delivery/test_delivery_gate.dart
sh tool/verify.sh --sdk-only
```

These programs use fixture responses and temporary directories. The transport
test exercises both acceptance and rejection. The publication check verifies
that an invalid review cannot grant permission to write a draft.

## Check the deployment environment

With trusted package sources and Flutter available, run `sh tool/verify.sh`.
Use `sh tool/checks/check_eval_image.sh` on a Docker host to check the packaged CLI.
For a real model, follow the [evaluation guide](evals.md) and
[publication test](../workflows/autonomous.md#test-publication-without-writing-to-github).
Record the SDK and model versions, trial counts, errors, calibration metrics
and skipped checks in a private report. Keep raw recordings and human labels
outside this checkout.

## Interpret the results

A successful transport check says nothing about answer quality. Inspect false
acceptances and false rejections separately. A short exact-answer task and
a code review require different evidence. Use held-out cases that reflect
the intended deployment before relying on a judge.
