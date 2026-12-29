#!/bin/bash
# Run from the repository root with Bash. No real brew, chezmoi or network.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home"

# Only these commands are on PATH while setup.sh runs.
stub() {
	printf '#!/bin/bash\n%s\n' "$2" >"$tmp/bin/$1"
	chmod +x "$tmp/bin/$1"
}
stub xcode-select 'exit 0'
# shellcheck disable=SC2016 # The stubs expand these when they run.
stub brew 'echo "$*" >>"$HOME/brew-calls"'

provision() {
	local tool
	for tool in chezmoi op pwsh; do
		# shellcheck disable=SC2016
		stub "$tool" 'echo "${0##*/} $*" >>"$HOME/tool-calls"'
	done
}
# run <works|fail|broken>: leaves the exit code in $status, answers n to the apply question
run() {
	: >"$tmp/home/brew-calls"
	: >"$tmp/home/tool-calls"
	status=0
	env -i HOME="$tmp/home" PATH="$tmp/bin" brew_mode="$1" /bin/bash setup.sh <<<n >"$tmp/log" 2>&1 || status=$?
}

# With all three commands in place, nothing is installed.
provision
run works
[[ $status == 0 && ! -s "$tmp/home/brew-calls" ]] || exit 1
[[ $(<"$tmp/home/tool-calls") == 'chezmoi init https://github.com/lukeevanstech/dotfiles.git' ]] || exit 1

# With one command missing, only its package is requested.
for pair in chezmoi:chezmoi 1password-cli:op powershell:pwsh; do
	package="${pair%%:*}"
	tool="${pair#*:}"

	# brew provides the command.
	provision
	mv "$tmp/bin/$tool" "$tmp/home/$tool"
	# shellcheck disable=SC2016
	stub brew 'echo "$*" >>"$HOME/brew-calls"
case $brew_mode in
  works) /bin/mv "$HOME/'"$tool"'" "$HOME/../bin/" ;;
  fail) exit 1 ;;
esac'
	run works
	[[ $status == 0 && $(<"$tmp/home/brew-calls") == "install $package" ]] || exit 1
	grep -Fq "$package installed." "$tmp/log"

	# brew fails, or succeeds without the command: setup stops before chezmoi runs.
	rm "$tmp/bin/$tool"
	for mode in fail broken; do
		run "$mode"
		[[ $status == 1 && $(<"$tmp/home/brew-calls") == "install $package" ]] || exit 1
		[[ ! -s "$tmp/home/tool-calls" ]] || exit 1
	done
	grep -Fq "its command $tool was not found on PATH" "$tmp/log"
done
echo 'Setup package tests passed'
