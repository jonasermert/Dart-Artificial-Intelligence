#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ "${1-}" = "--sdk-only" ]; then
  shift
  repository=false
  if [ "$#" -eq 1 ] && [ "$1" = "--repository" ]; then
    repository=true
    head=$(git rev-parse --verify HEAD)
  elif [ "$#" -ne 0 ]; then
    echo "Usage: sh tool/verify.sh [--sdk-only [--repository]]" >&2
    exit 64
  fi
  # Keep the working directory at the root for examples/ and SDK build inputs.
  set -- test/packaging/test_notices.dart tool/checks/check_licenses.dart tool/checks/check_docker_context.dart test/delivery/test_delivery_gate.dart test/delivery/test_worker_runtime.dart test/delivery/test_worker_retries.dart test/delivery/test_feature_runtime.dart test/knowledge/test_overlap_changes.dart test/knowledge/test_overlap_groups.dart \
    test/knowledge/test_overlap_markdown.dart test/knowledge/test_overlap_summary.dart \
    test/knowledge/test_word_marks.dart test/knowledge/test_word_triples.dart \
    test/retrieval/test_rag_refresh.dart test/retrieval/test_rag_process.dart \
    test/retrieval/test_rag_services.dart test/retrieval/test_system_sqlite.dart
  dart analyze test/eval_check.dart test/eval_transport_check.dart cli/eval_command.dart "$@" test/sessions/test_profiles.dart tool/retrieval/build_sdk_index.dart test/retrieval/test_rag_models.dart
  dart test/sessions/test_profiles.dart --sdk-only
  dart test/eval_check.dart
  dart test/eval_transport_check.dart --sdk-only
  for file do
    dart "$file"
  done
  tmp=$(mktemp -d)
  trap 'rm -f "$tmp/rag-index"; rmdir "$tmp"' EXIT
  dart tool/retrieval/build_sdk_index.dart "$tmp/rag-index"
  dart test/retrieval/test_rag_models.dart "$tmp/rag-index"
  if [ "$repository" = true ]; then
    dart analyze test/retrieval/test_sdk_repository.dart tool/retrieval/compare_retrieval.dart
    dart test/retrieval/test_sdk_repository.dart "$tmp/rag-index"
    dart tool/retrieval/compare_retrieval.dart
    if [ "$head" != "$(git rev-parse --verify HEAD)" ]; then
      echo "Repository HEAD changed during verification" >&2
      exit 1
    fi
  fi
  echo "SDK-only checks passed. Package, Flutter, Docker and live model checks were not run."
  exit 0
fi
if [ "$#" -ne 0 ]; then
  echo "Usage: sh tool/verify.sh [--sdk-only [--repository]]" >&2
  exit 64
fi
dart tool/checks/check_docker_context.dart
dart tool/checks/check_licenses.dart
(cd tool/rag_index && dart pub get --enforce-lockfile && dart analyze && dart test/test_persist.dart)
dart test/packaging/test_notices.dart
dart pub get --offline || dart pub get
dart analyze agent.dart cli test
for file in test/check.dart test/integration.dart \
  test/core/test_*.dart \
  test/integrations/test_*.dart \
  test/knowledge/test_*.dart \
  test/planning/test_*.dart \
  test/prompts/test_*.dart \
  test/sessions/test_*.dart \
  test/workflows/test_*.dart; do
  case "$file" in
    test/knowledge/test_collection_workflow.dart)
      (tmp=$(mktemp -d)
       trap 'rm -f "$tmp/dai"; rmdir "$tmp"' EXIT
       dart compile exe agent.dart -o "$tmp/dai"
       dart "$file" "$tmp/dai") ;;
    *) dart "$file" ;;
  esac
done
dart test/eval_check.dart
dart test/eval_transport_check.dart
dart test/delivery/test_delivery_gate.dart
dart test/delivery/test_discovery_runtime.dart
dart test/delivery/test_worker_runtime.dart
dart test/delivery/test_feature_runtime.dart
(cd packages/dart_evals
 dart pub get --offline
 dart analyze
 dart run test/check.dart)
(cd eval_dashboard
 flutter --suppress-analytics pub get --offline || flutter --suppress-analytics pub get
 dart analyze
 flutter --suppress-analytics test --no-pub)
if [ -d automation ]; then
  (cd automation
   dart pub get --offline || dart pub get
   dart analyze
   for file in check_*.dart; do dart "$file"; done)
fi
(cd desktop
 flutter --suppress-analytics pub get --offline || flutter --suppress-analytics pub get
 dart analyze
 flutter --suppress-analytics test --no-pub)
if [ -d marketplace ]; then
  (cd marketplace
   dart pub get --offline || dart pub get
   dart analyze
   dart check_events.dart
   dart check_listing.dart)
fi
