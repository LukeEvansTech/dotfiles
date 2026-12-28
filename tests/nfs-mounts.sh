#!/bin/bash
# Run from the repository root with Bash and jq. No real op, sudo or mount.
set -euo pipefail
script=run_once_setup-nfs-mounts.sh.tmpl
# The script holds no template tags, so its source is also its rendered text.
if grep -Fq '{{' "$script"; then exit 1; fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd -P "$tmp" && pwd -P)
home="$tmp/home"
mkdir -p "$tmp/bin" "$home"

# Only these commands are on PATH while the script runs.
for tool in date grep jq mkdir whoami; do
	ln -s "$(command -v "$tool")" "$tmp/bin/$tool"
done
cat >"$tmp/bin/uname" <<'STUB'
#!/bin/bash
echo Darwin
STUB
cat >"$tmp/bin/sleep" <<'STUB'
#!/bin/bash
exec /bin/sleep 1
STUB
cat >"$tmp/bin/op" <<'STUB'
#!/bin/bash
{ printf '<%s>' "$@"; echo; } >>"$HOME/op-calls"
case "$1 $2" in
  'account list') ;;
  'item list') [[ -f $HOME/list.json ]] && printf '%s\n' "$(<"$HOME/list.json")" ;;
  'item get') printf '%s\n' "$(<"$HOME/item-$3.json")" ;;
  *) exit 1 ;;
esac
STUB
cat >"$tmp/bin/mount" <<'STUB'
#!/bin/bash
[[ $# == 0 ]] || exit 1
printf '%s\n' "$(<"$HOME/mounted")"
STUB
cat >"$tmp/bin/sudo" <<'STUB'
#!/bin/bash
[[ $1 != -n ]] || exit 0
{ printf '<%s>' "$@"; echo; } >>"$HOME/sudo-calls"
case $1 in
  -v | chown) ;;
  mkdir) "$@" ;;
  mount) echo "$6 on $7 (nfs, nodev)" >>"$HOME/mounted" ;;
  tee) while IFS= read -r line; do echo "$line" >>"$HOME/fstab-lines"; done ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$tmp/bin/uname" "$tmp/bin/sleep" "$tmp/bin/op" "$tmp/bin/mount" "$tmp/bin/sudo"

item() {
	jq -n --arg server "$2" --arg remote "$3" --arg local "$4" --arg options "$5" --arg fstab "$6" \
		'{fields: [{label: "server", value: $server}, {label: "remote_path", value: $remote},
		{label: "local_path", value: $local}, {label: "options", value: $options},
		{label: "add_to_fstab", value: $fstab}]}' >"$home/item-$1.json"
}
item one nas.example /export/one "$home/mnt/one" '' false
item two nas.example /export/two "$home/mounts/two" ro,nosuid true
item place nas.example /export/place "$tmp/elsewhere" '' false
item option nas.example /export/option "$home/mnt/option" rw,other false
items='[{"id":"one","title":"First"},{"id":"two","title":"Second"},{"id":"place","title":"Place"},{"id":"option","title":"Option"}]'

# run <answer> [NAME=value...]: leaves the exit code in $status
run() {
	local answer="$1"
	shift
	: >"$home/op-calls"
	: >"$home/sudo-calls"
	: >"$home/fstab-lines"
	status=0
	env -i HOME="$home" PATH="$tmp/bin" "$@" /bin/bash "$script" <<<"$answer" >"$tmp/log" 2>&1 || status=$?
}
no_changes() {
	[[ ! -s $home/sudo-calls && ! -s $home/fstab-lines && ! -s $home/mounted ]] || exit 1
	[[ ! -e $home/mnt && ! -e $home/mounts ]] || exit 1
}
: >"$home/mounted"
echo "$items" >"$home/list.json"

# No vault named: a message, a failure, and no call to 1Password at all.
for setting in OTHER=x NFS_MOUNT_VAULT= 'NFS_MOUNT_VAULT=  '; do
	run y "$setting"
	[[ $status == 1 && ! -s $home/op-calls ]] || exit 1
	no_changes
	grep -Fq 'NFS_MOUNT_VAULT is not set' "$tmp/log"
	grep -Fq 'export NFS_MOUNT_VAULT="<vault name>"' "$tmp/log"
	grep -Fq "bash \"\$(chezmoi source-path)/$script\"" "$tmp/log"
done

# Each vault name arrives as one unchanged argument in every item call.
# shellcheck disable=SC2016 # The name must stay unexpanded.
for vault in Mounts 'Home Mounts' '$(: >"$HOME/ran") `: >"$HOME/ran"`; * "a" \b '\''c'\''' '--all'; do
	run n "NFS_MOUNT_VAULT=$vault"
	[[ $status == 0 && ! -e $home/ran ]] || exit 1
	no_changes
	{
		echo '<account><list>'
		echo "<item><list><--tags><nfs-mount><--vault><$vault><--format><json>"
		for id in one two place option; do
			echo "<item><get><$id><--vault><$vault><--format><json>"
		done
	} >"$tmp/expected"
	diff -u "$tmp/expected" "$home/op-calls"
done

# The preview lists the usable items, and the others are skipped with a reason.
grep -Fq 'Place: local_path is not an allowed mount point' "$tmp/log"
grep -Fq 'Option: options contains an unsupported flag or value' "$tmp/log"
[[ $(grep -c '^    server: ' "$tmp/log") == 2 ]] || exit 1
grep -Fxq '    remote path:       /export/one' "$tmp/log"
grep -Fxq '    options:           resvport,rw,noatime' "$tmp/log"
grep -Fxq '    add to /etc/fstab: yes' "$tmp/log"
grep -Fq 'Operation canceled' "$tmp/log"

# A vault that cannot be read, and one without tagged items.
rm "$home/list.json"
run y NFS_MOUNT_VAULT=Mounts
[[ $status == 1 ]] || exit 1
no_changes
echo '[]' >"$home/list.json"
run y NFS_MOUNT_VAULT=Mounts
[[ $status == 0 ]] || exit 1
no_changes

# After a yes, the commands run directly with the fields as single arguments.
echo "$items" >"$home/list.json"
run y NFS_MOUNT_VAULT=Mounts
[[ $status == 0 ]] || exit 1
owner="$(whoami):staff"
cat >"$tmp/expected" <<EXPECTED
<-v>
<mkdir><-p><--><$home/mnt>
<mkdir><--><$home/mnt/one>
<chown><-h><$owner><$home/mnt/one>
<mount><-t><nfs><-o><resvport,rw,noatime><nas.example:/export/one><$home/mnt/one>
<mkdir><-p><--><$home/mounts>
<mkdir><--><$home/mounts/two>
<chown><-h><$owner><$home/mounts/two>
<mount><-t><nfs><-o><ro,nosuid><nas.example:/export/two><$home/mounts/two>
<tee><-a></etc/fstab>
EXPECTED
diff -u "$tmp/expected" "$home/sudo-calls"
echo "nas.example:/export/two $home/mounts/two nfs ro,nosuid 0 0" | diff -u - "$home/fstab-lines"
[[ $(grep -c . "$home/mounted") == 2 ]] || exit 1

# With mounts in place, a run without a vault leaves them alone.
cp "$home/mounted" "$tmp/mounted"
run y
[[ $status == 1 && ! -s $home/op-calls && ! -s $home/sudo-calls ]] || exit 1
cmp "$tmp/mounted" "$home/mounted"
[[ -d $home/mnt/one && -d $home/mounts/two ]] || exit 1
echo 'NFS mount tests passed'
