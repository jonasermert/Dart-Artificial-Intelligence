# GitHub Marketplace · private submission kit

**Draft only.** No public app, listing, price, operator or production service has been configured. The suggested name and free plan are proposals. Verify name availability and plan terms before submission.

## Listing copy

### Explore selected projects with dai

Connect your GitHub installation to a terminal or desktop workspace. Pick a repository, inspect open issues and pull requests, then choose which title to bring into a local conversation. You can also use the assistant without connecting GitHub.

### Review a change before you respond

A separately configured review worker prepares draft feedback from selected GitHub events. Inspect the target, revision, and proposed comment before posting it. Reviews can contain mistakes and cover only part of a change. The worker does not approve or merge pull requests. Operators supply their own runtime and model.

### What gets shared

The project picker uses read-only access. The review worker needs separate credentials and requires additional permissions for posting. Named conversations and review drafts may contain repository information. Choose an appropriate model endpoint and apply your organization's retention rules.

## Assets and checks

Use the badge and feature text colors in listing.json. The two 1280 × 920 screenshots are rendered from the Flutter widgets in the German locale using a test surface. Replace them if the production UI changes. The feature background is 965 × 482 and the logo is 512 × 512.

    dart pub get
    dart analyze
    dart check_events.dart
    dart check_listing.dart
    dart check_listing.dart --release

The last command intentionally exits 2 while private. It checks image dimensions, required fields and approval flags. It cannot verify domain ownership, legal compliance, link reachability or GitHub approval. There is no publishing action.

## Purchase notification pilot

Use a separate service user with a restrictive umask and a dedicated DAI_MARKETPLACE_SECRET of at least 32 random characters. Run dart events.dart behind HTTPS on /marketplace routed to 127.0.0.1:8788. Configure the Marketplace webhook separately from repository events. Use test deliveries only. Verify signature configuration and event versions with GitHub before going live.

The process accepts signed notifications for purchase, change, pending change, pending cancellation of a change, and cancellation. The local inbox under ~/.dai/marketplace retains numeric account ID, plan ID, action and effective date keyed by payload digest. Set retention and deletion policies before onboarding users. Review notifications, monitor failures and reconcile missed events with the Marketplace API. No billing or access entitlement is changed automatically.

## Remaining operator decisions

1. Select an independent organization and confirm publishing authority. Keep real deployment contacts outside the source tree.
2. Run an end-to-end private pilot, including uninstallation, revoked access, sandbox events, data deletion and comment approval.
3. Approve pricing and legal documents. Provide working HTTPS links for the homepage, installation, support, terms and privacy. Verify them in a clean browser.
4. Only after a separate release decision, change the availability of the app, complete the Marketplace draft, confirm current requirements and submit for review. A private or invitation-only app must stay out of public submission.

[Listing requirements](https://docs.github.com/en/apps/github-marketplace/creating-apps-for-github-marketplace/requirements-for-listing-an-app) · [Artwork](https://docs.github.com/en/apps/github-marketplace/listing-an-app-on-github-marketplace/writing-a-listing-description-for-your-app) · [Plan events](https://docs.github.com/en/apps/github-marketplace/using-the-github-marketplace-api-in-your-app/webhook-events-for-the-github-marketplace-api)
