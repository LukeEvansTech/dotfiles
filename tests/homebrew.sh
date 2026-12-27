#!/bin/bash
# Run from the repository root with Bash and chezmoi. No apply or real brew.
set -euo pipefail
template=run_onchange_darwin-install-packages.sh.tmpl
[[ ! -e run_onchange_darwin-install-homebrew.sh.tmpl ]]
chezmoi=$(command -v chezmoi)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home" "$tmp/source/.chezmoidata"
cat >"$tmp/bin/brew" <<'STUB'
#!/bin/bash
set -eu
echo "$*" >>"$HOME/calls"
if [[ "$1" == "$fail" ]]; then exit 1; fi
case $1 in
  bundle)
    [[ -z ${HOMEBREW_BUNDLE_FORCE_INSTALL_CLEANUP-}${HOMEBREW_BUNDLE_INSTALL_CLEANUP-} ]]
    [[ $HOMEBREW_NO_INSTALL_CLEANUP == 1 ]]
    cat >"$HOME/Brewfile"
    ;;
  list)
    if [[ $2 == --cask && $fail == cask-list ]]; then exit 1; fi
    if [[ $# == 5 ]]; then
      if [[ $fail == resolve ]]; then exit 1; fi
      case $5 in
        vendor/tap/same) echo same ;;
        old-alias) echo old ;;
        app-alias) echo old-app ;;
        *) exit 1 ;;
      esac
      exit
    fi
    case $2 in
      --formula) printf '%s\n' keep manual old protected-lib git in-use same ;;
      --cask) printf '%s\n' unrelated old-app same ;;
    esac
    ;;
  deps) echo protected-lib ;;
  uses) cat >/dev/null; if [[ $3 == in-use ]]; then echo manual; fi ;;
  uninstall)
    cat >/dev/null
    [[ $HOMEBREW_NO_AUTOREMOVE == 1 ]]
    echo "$2 $3" >>"$HOME/removals"
    ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$tmp/bin/brew"

render() {
	echo "packages: {darwin: {$1}}" >"$tmp/source/.chezmoidata/homebrew.yaml"
	env -i HOME="$tmp/home" PATH=/usr/bin:/bin "$chezmoi" --source "$tmp/source" \
		--override-data '{"chezmoi":{"os":"darwin"}}' --refresh-externals=never \
		execute-template <"$template" >"$tmp/script"
	test -s "$tmp/script"
}
run() {
	: >"$tmp/home/calls"
	: >"$tmp/home/removals"
	env -i HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" fail="${1-}" \
		HOMEBREW_BUNDLE_FORCE_INSTALL_CLEANUP=1 HOMEBREW_BUNDLE_INSTALL_CLEANUP=1 \
		/bin/bash "$tmp/script"
}

initial='brews: [keep, old, git, protected-lib, in-use, same], casks: [old-app]'
later='brews: [keep], casks: []'
state="$tmp/home/.local/state/chezmoi/homebrew/managed"
render "$initial"
run
[[ $(grep -c '^bundle ' "$tmp/home/calls") == 1 && ! -s "$tmp/home/removals" ]]
grep -Fxq 'brew "keep"' "$tmp/home/Brewfile"
grep -Fxq 'cask "old-app"' "$tmp/home/Brewfile"
cp "$state" "$tmp/baseline"

render 'brews: [keep, old-alias, git, protected-lib, in-use, same], casks: [app-alias]'
if run resolve; then exit 1; fi
cmp "$tmp/baseline" "$state"
[[ ! -s "$tmp/home/removals" ]]
run
[[ ! -s "$tmp/home/removals" ]]
grep -Fxq 'formula old' "$state"
grep -Fxq 'cask old-app' "$state"
cp "$state" "$tmp/baseline"

render "$later"
for failure in bundle list cask-list deps uses; do
	if run "$failure"; then exit 1; fi
	cmp "$tmp/baseline" "$state"
	[[ ! -s "$tmp/home/removals" ]]
done
mkdir "${state%/*}/pending"
if run 2>/dev/null; then exit 1; fi
rmdir "${state%/*}/pending"
cmp "$tmp/baseline" "$state"
run >"$tmp/log"
grep -Fq 'Keeping dependency in-use' "$tmp/log"
grep -Fq 'Keeping protected formula git' "$tmp/log"
[[ $(grep -c '^bundle ' "$tmp/home/calls") == 1 ]]
printf '%s\n' '--cask old-app' '--formula old' '--formula same' >"$tmp/expected"
LC_ALL=C sort "$tmp/home/removals" | diff -u "$tmp/expected" -
run
[[ ! -s "$tmp/home/removals" ]]

render 'brews: [keep, same], casks: []'
run
render 'brews: [keep, vendor/tap/same], casks: []'
run
[[ ! -s "$tmp/home/removals" ]]

render "$later"
cp "$tmp/baseline" "$state"
run uninstall 2>/dev/null
grep -q '^uninstall ' "$tmp/home/calls"
run
[[ ! -s "$tmp/home/removals" ]]

cp "$tmp/baseline" "$state"
echo 'formula manual' >>"$state"
run
[[ ! -s "$tmp/home/removals" ]]
rm "$state"
run
[[ ! -s "$tmp/home/removals" ]]
if render 'brews: []' 2>/dev/null; then exit 1; fi
if render 'brews: [--force], casks: []' 2>/dev/null; then exit 1; fi
echo 'Homebrew cleanup tests passed'
