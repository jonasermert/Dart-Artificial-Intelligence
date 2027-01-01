# dai Assistant for IntelliJ IDEA

## Install the plugin

1. [Install the standalone CLI](../README.md#2-install-the-standalone-command) and verify that `$HOME/.local/bin/dai --version` works. Start Ollama and install the model configured in dai.
2. [Build the ZIP](#build-from-source). In IntelliJ IDEA on platform 251 or newer, open **Settings → Plugins → Gear → Install Plugin from Disk**.
3. Select `dai-intellij-3.0.0.zip` and restart the IDE if prompted. The plugin and CLI have separate version numbers.

## Ask about a selection

Select a method and choose **Tools → Ask dai…** or use the editor context menu. Review the selection and add a question such as *Which edge cases should I test?* Choose **OK** to see the response in a separate window.

The plugin passes multiline text through `--stdin` without granting directory access. It leaves the editor and project files unchanged. Remove secrets from the preview and use a local Ollama model to keep the selection on your machine.

## Build from source

With JDK 21 and `zip` on your path, run this from the `intellij` directory. Adjust `IDE_HOME` for your installation.

```sh
IDE_HOME="/Applications/IntelliJ IDEA.app/Contents" sh build.sh
```

The build creates `dai-intellij-3.0.0.zip` in this directory.
