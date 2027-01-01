# Connect a private GitHub App

A GitHub App installation grants access to selected repositories. Install the [CLI](../../README.md#quick-start) separately. You can also use `gh dai` in place of `dai` throughout this guide.

## Register a private test app

1. Run `dai app register https://example.org` with your own HTTPS homepage. This prints a registration URL. Open it to review the settings.
2. Check the owner before saving. The generated link opens personal settings. To use an organization, create the app in its settings instead. Choose an available name and a description such as *Explore open issues and pull requests in selected repositories with your local assistant.*
3. Enable device flow, disable webhooks for this interactive client and limit installation to the owning account. Keep the automatic metadata permission. Give **Issues** and **Pull requests** read-only access. Leave contents, write access and account permissions disabled. The [automation worker](../../automation/README.md) has a separate setup.
4. Copy the client ID and the slug from the app URL. The numeric app ID is a different value. This client needs neither a private key nor a client secret.

```sh
export DAI_APP_CLIENT_ID='CLIENT_ID'
export DAI_APP_SLUG='APP-SLUG'
dai app install
```

Review the printed link and open it in a browser. Grant access only to the intended test repositories. Start with a repository containing no sensitive information.

## Inspect repositories and open work

```sh
dai app repos
dai app repos --json
dai app open
dai app open OWNER/REPOSITORY
dai app open OWNER/REPOSITORY --summary
```

Each invocation that needs access starts a fresh device authorization, independent of GitHub CLI login. Verify the app and enter the code only at [GitHub device login](https://github.com/login/device). The client keeps tokens in memory. Exiting leaves server-side grants in place.

- `repos --json` writes a list of full repository names to standard output. Login instructions go to standard error.
- `open` checks the selection against the installation. It requests up to 20 open entries from the issues endpoint and up to 20 pull requests. The issues endpoint also returns pull requests, which dai filters out of the issue list. Treat the result as a sample.
- `--summary` asks for additional consent before sending titles, numbers and item types to the configured Ollama model. The model receives no tools. Use a local model for confidential work. Keep tokens out of prompts, logs and configuration files.

## Verify the private pilot

1. Run `dart test/integrations/test_github_app.dart` from the repository root. Mock tests cover denial, expiration, polling delays, pagination and inaccessible repositories.
2. Create two test repositories and grant access to one. Compare the listing with an explicit request for each repository. Remove the grant and repeat.
3. Launch the desktop app with the client ID in its environment and open the GitHub project selector. Check that the same repository restrictions apply.
4. Revoke the installation and user authorization separately in GitHub settings. Before adding persistent sign-in, plan for OS keychain storage, expiration and revocation.

## Before public distribution

GitHub displays the app owner. Review the intended organization, product name, logo, website, support, terms and privacy policy. Keep installation private until approval. Enabling installations for other accounts, adding a public installation link and listing on Marketplace are separate decisions.

[Registration parameters](https://docs.github.com/en/apps/sharing-github-apps/registering-a-github-app-using-url-parameters) · [Device flow](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app) · [Installations](https://docs.github.com/en/rest/apps/installations)
