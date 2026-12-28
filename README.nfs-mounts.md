# NFS Mounts with 1Password Integration

This document explains how to set up NFS mounts using 1Password for credential storage with chezmoi.

## Quick Start

1. **Name the vault**: set `NFS_MOUNT_VAULT` on each machine (see [Choosing the Vault](#choosing-the-vault))

2. **Store mount details in 1Password**:
   - Create a Secure Note with tag `nfs-mount` in that vault
   - Add required fields: `server`, `remote_path`, `local_path`
   - Optional fields: `options`, `add_to_fstab`

3. **Apply configuration for the first time**:

   ```bash
   chezmoi apply
   ```

## Choosing the Vault

The script reads items from one 1Password vault, named by the environment variable `NFS_MOUNT_VAULT`. Choose a vault that only you can edit. Set the variable on each machine in a file that these dotfiles do not manage, for example `~/.zprofile`:

```bash
export NFS_MOUNT_VAULT="<vault name>"
```

Open a new terminal, then run setup. Quotes keep a name with spaces in one piece.

Without the variable, the script reads no items, changes nothing, prints what to set and ends with an error. `chezmoi apply` reports that error and starts the script again on the next apply. Existing mounts and `/etc/fstab` entries stay as they are.

A new version of the script also runs again at the next `chezmoi apply` on every machine. With the vault set, it lists the mounts and asks for confirmation as usual. On a machine that needs no NFS mounts, name a vault without tagged items, and the script finishes without changes.

## 1Password Item Setup

### Required Fields

| Field         | Description        | Example                       |
| ------------- | ------------------ | ----------------------------- |
| `server`      | NFS server address | `192.168.1.100`               |
| `remote_path` | Path on NFS server | `/exports/data`               |
| `local_path`  | Local mount point  | `/Users/username/mounts/data` |

### Optional Fields

| Field          | Description       | Default               |
| -------------- | ----------------- | --------------------- |
| `options`      | Mount options     | `resvport,rw,noatime` |
| `add_to_fstab` | Add to /etc/fstab | `false`               |

### Field Rules

The script checks the fields of an item before it uses them. It skips an item with a message when a check fails:

- `server`: a hostname or an address
- `remote_path`: an absolute path without `..`, spaces or backslashes
- `local_path`: an absolute path without `..` or backslashes, below `$HOME/mnt`, `$HOME/mounts` or `/Volumes`. Use the full path in the item. Spaces are allowed only when `add_to_fstab` is `false`
- `options`: a comma-separated list without spaces or empty entries. Use the [supported flags and values](docs/docs/nfs-mounts.md#mount-options) or leave it blank for `resvport,rw,noatime`.

A mount point cannot be a home directory itself, a symbolic link, the `Library` directory of a home directory or a place below it, or a path in which any part starts with a dot. Both the requested path and the path after resolving parent links must be below an entry in `ALLOWED_MOUNT_PARENTS`. Edit this list and the option settings at the top of the script to customise the defaults.

The confirmation shows the path with parent links resolved. The script uses that path for the mount and any persistent entry. Choose separate destinations, since a mount cannot be inside another mount in the same list.

For persistent mounts, the share, resolved destination and NFS type must match any existing entry for that share or destination in `/etc/fstab`. If the script asks you to review an entry, check its path before running setup again.

### Example Item

```text
Title: NFS Mount - Home Server
Tag: nfs-mount

Fields:
- server: 192.168.1.100
- remote_path: /exports/data
- local_path: /Users/username/mounts/data
- options: resvport,rw,noatime
- add_to_fstab: true
```

## How It Works

The script:

1. Retrieves items with tag `nfs-mount` from the vault in `NFS_MOUNT_VAULT` and checks their fields
2. Shows the mounts and asks for confirmation
3. Creates local mount points if needed
4. Mounts NFS shares
5. Optionally adds entries to /etc/fstab

After adding or correcting an item, changing the vault or declining an earlier confirmation, run `bash "$(chezmoi source-path)/run_once_setup-nfs-mounts.sh.tmpl"`. This repeats just the mount setup. Chezmoi remembers scripts that succeeded during `chezmoi apply` by content. Changing an item alone leaves that record unchanged.

## Troubleshooting

- **`NFS_MOUNT_VAULT` is not set**: Name the vault as described in [Choosing the Vault](#choosing-the-vault), then run setup again
- **Authentication**: Run `op signin` before using the script
- **Permissions**: Script requires sudo access for mounting
- **Logs**: Check console output for error messages

## Management

- **Add mount**: Create new 1Password item with tag `nfs-mount` in the vault named by `NFS_MOUNT_VAULT`
- **Remove mount**:
  1. Delete 1Password item
  2. Unmount: `sudo umount /path/to/mount`
  3. Remove from fstab if added
