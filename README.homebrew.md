# Homebrew Package Management

This document explains how Homebrew packages are managed with chezmoi.

## Quick Start

1. **Add packages to configuration**:
   - Edit `.chezmoidata/homebrew.yaml` to add or remove packages
   - Packages are organized into `brews` (command-line tools) and `casks` (applications)

2. **Apply configuration**:

   ```bash
   chezmoi apply
   ```

## Configuration Structure

The package configuration is stored in `.chezmoidata/homebrew.yaml`:

```yaml
packages:
  darwin:
    brews:
      - "git" # Command-line tools
      - "python"
    casks:
      - "firefox" # Applications
      - "visual-studio-code"
```

### Package Types

| Type    | Description                            | Example                 |
| ------- | -------------------------------------- | ----------------------- |
| `brews` | Command-line tools and libraries       | `git`, `python`, `jq`   |
| `casks` | macOS applications and larger binaries | `firefox`, `powershell` |

## How It Works

On macOS, `run_onchange_darwin-install-packages.sh.tmpl` runs `brew bundle`
once when the rendered script changes. Keep both `brews` and `casks` in the
configuration. Use `[]` to request an empty list.

### Cleanup

The first successful run records each configured name, its type and the
installed name it resolved to. It removes nothing. Later runs consider
only recorded entries explicitly dropped from the configuration. Packages
installed by hand outside those lists are left alone. Protected tools such as
Git and dependencies stay installed. A change to a Homebrew alias keeps the
same package. If an alias changes its target, the old target stays installed.
If the installed name cannot be verified, cleanup stops.
The script does not force removal of older versions or retry skipped packages.

Homebrew reads `brew.env` again on every call. The script stops before
installation if a file can turn on bundle cleanup, override the cleanup
safeguards or redirect the configuration directory. Set a custom directory
in the shell instead. Homebrew can clean up older versions outside this run.

The private record lives at `$XDG_STATE_HOME/chezmoi/homebrew/managed`, under
`~/.local/state` by default. A missing or damaged record starts a fresh
baseline. If installation or a dependency check fails, fix the error and run
`chezmoi apply` again. A refused uninstall is reported for manual review and
will not be retried automatically. If a hard stop leaves a `pending` directory
beside the record, confirm no package run is active before moving it aside.

## Adding New Packages

To add a new package:

1. Find the package name using `brew search [package]`
2. Determine if it's a brew or cask:
   - Command-line tools are usually brews
   - Applications are usually casks
3. Add to the appropriate section in `.chezmoidata/homebrew.yaml`
4. Run `chezmoi apply` to install

## Removing Packages

To remove a package:

1. Delete the package from `.chezmoidata/homebrew.yaml`
2. Run `chezmoi apply` to remove eligible packages

## Troubleshooting

- **Installation failures**: Check if the package name is correct
- **Removal failures**: The package might be a dependency of another package
- **Performance issues**: Large casks may take time to download and install

## Management Tips

- Add comments to document what each package does
- Group related packages together
- Consider using `brew info [package]` to learn more about a package before adding it
