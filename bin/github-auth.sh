#!/usr/bin/env bash

set -euE -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
COMMON_LIB="${SCRIPT_DIR}/lib/common.sh"

if [[ ! -r "$COMMON_LIB" ]]; then
	echo "Error: Missing common helper library: $COMMON_LIB" >&2
	exit 1
fi

# shellcheck disable=SC1090
source "$COMMON_LIB"

SSH_DIR="${HOME}/.ssh"
GITHUB_KEY="${SSH_DIR}/id_ed25519"
SSH_CONFIG="${SSH_DIR}/config"

ensure_ssh_dir() {
	mkdir -p "$SSH_DIR"
	chmod 700 "$SSH_DIR"
}

require_command() {
	local cmd="$1"
	if ! command -v "$cmd" >/dev/null 2>&1; then
		log_error "Required command not found: $cmd"
		return 1
	fi
}

read_secret_from_tty() {
	local prompt="$1"
	local out_var="$2"
	local input=""
	local pad=""
	pad="$(ui_content_pad)"

	if [[ ! -r /dev/tty ]]; then
		log_error "Interactive input is required for passphrase entry."
		return 1
	fi

	printf '%b%s%s\033[K\033[?25h' "${COLOR_BG}" "$pad" "$prompt" >/dev/tty
	trap 'stty echo </dev/tty 2>/dev/null || true; printf "\033[?25l\n" >/dev/tty 2>/dev/null || true' INT TERM
	stty -echo </dev/tty
	if ! IFS= read -r input </dev/tty; then
		stty echo </dev/tty 2>/dev/null || true
		trap - INT TERM
		printf '\033[?25l\n' >/dev/tty 2>/dev/null || true
		return 1
	fi
	stty echo </dev/tty 2>/dev/null || true
	trap - INT TERM
	printf '\033[?25l\n' >/dev/tty

	printf -v "$out_var" '%s' "$input"
	return 0
}

prompt_yes_no() {
	local prompt="$1"
	local default_yes="$2"
	local answer

	while true; do
		if ! read_from_tty "$prompt" answer; then
			log_error "Interactive input is required."
			return 1
		fi

		case "${answer,,}" in
			y|yes)
				return 0
				;;
			n|no)
				return 1
				;;
			"")
				if [[ "$default_yes" == "true" ]]; then
					return 0
				fi
				return 1
				;;
			*)
				log_warn "Please answer yes or no."
				;;
		esac
	done
}

key_exists() {
	local key_path="$1"
	[[ -f "$key_path" ]]
}

prompt_generation_passphrase() {
	local key_label="$1"
	local out_var="$2"
	local passphrase=""
	local confirm=""

	while true; do
		if ! read_secret_from_tty "Enter passphrase for ${key_label} key (required): " passphrase; then
			return 1
		fi

		if [[ -z "$passphrase" ]]; then
			log_warn "Passphrase cannot be empty for new key generation."
			continue
		fi

		if ! read_secret_from_tty "Confirm passphrase for ${key_label} key: " confirm; then
			return 1
		fi

		if [[ "$passphrase" != "$confirm" ]]; then
			log_warn "Passphrase mismatch. Please try again."
			continue
		fi

		printf -v "$out_var" '%s' "$passphrase"
		return 0
	done
}

generate_key_if_missing() {
	local key_path="$1"
	local comment="$2"
	local key_label="$3"
	local passphrase=""

	if key_exists "$key_path"; then
		log_info "${key_label} key already exists at ${key_path}; keeping existing key."
		return 0
	fi

	log_phase "Generate ${key_label} Key"
	log_info "No existing key found. Generating encrypted key at ${key_path}."

	if ! prompt_generation_passphrase "$key_label" passphrase; then
		return 1
	fi

	ssh-keygen -q -t ed25519 -C "$comment" -f "$key_path" -N "$passphrase"
	log_success "Generated encrypted ${key_label} key."
}

verify_key_passphrase() {
	local key_path="$1"
	local passphrase="$2"

	ssh-keygen -y -P "$passphrase" -f "$key_path" >/dev/null 2>&1
}

prompt_existing_key_passphrase() {
	local key_label="$1"
	local out_var="$2"
	local passphrase=""

	if ! read_secret_from_tty "Enter passphrase for existing ${key_label} key (leave empty if none): " passphrase; then
		return 1
	fi

	printf -v "$out_var" '%s' "$passphrase"
	return 0
}

ensure_public_key_file() {
	local key_path="$1"
	local passphrase="$2"

	if [[ -f "${key_path}.pub" ]]; then
		return 0
	fi

	if ! ssh-keygen -y -P "$passphrase" -f "$key_path" >"${key_path}.pub"; then
		return 1
	fi

	chmod 644 "${key_path}.pub"
}

print_key_block() {
	local title="$1"
	local pub_path="$2"

	log_phase "$title"
	echo "----- BEGIN ${title^^} -----"
	cat "$pub_path"
	echo "----- END ${title^^} -----"
}

show_public_keys_if_requested() {
	if ! prompt_yes_no "Print GitHub SSH public key now? [Y/n]: " true; then
		log_info "Skipping public key output by user choice."
		return 10
	fi

	local github_passphrase=""

	if ! prompt_existing_key_passphrase "GitHub" github_passphrase; then
		return 2
	fi
	if ! verify_key_passphrase "$GITHUB_KEY" "$github_passphrase"; then
		log_error "GitHub key passphrase validation failed."
		return 2
	fi

	if ! ensure_public_key_file "$GITHUB_KEY" "$github_passphrase"; then
		log_error "Unable to generate/read GitHub public key file."
		return 2
	fi

	print_key_block "GitHub Public Key" "${GITHUB_KEY}.pub"
	echo ""

	return 0
}

write_ssh_config() {
	local start_marker="# BEGIN HYPRVIBE GITHUB SSH"
	local end_marker="# END HYPRVIBE GITHUB SSH"
	local block
	block="${start_marker}"$'\n'"Host github.com"$'\n'"  HostName github.com"$'\n'"  User git"$'\n'"  IdentityFile ~/.ssh/id_ed25519"$'\n'"  AddKeysToAgent yes"$'\n'"${end_marker}"

	touch "$SSH_CONFIG"
	chmod 600 "$SSH_CONFIG"

	if grep -Fq "$start_marker" "$SSH_CONFIG"; then
		log_info "Existing hyprvibe SSH block detected in ${SSH_CONFIG}. Replacing it."
		local tmp_config
		tmp_config="$(mktemp)"
		awk -v start="$start_marker" -v end="$end_marker" -v block="$block" '
			$0 == start { in_block=1; print block; next }
			$0 == end { in_block=0; next }
			!in_block { print }
		' "$SSH_CONFIG" > "$tmp_config"
		mv "$tmp_config" "$SSH_CONFIG"
		chmod 600 "$SSH_CONFIG"
		log_success "Replaced hyprvibe SSH block in ${SSH_CONFIG}."
	elif grep -qiE '^[[:space:]]*Host[[:space:]]+([^#]*[[:space:]])?github\.com([[:space:]]|$)' "$SSH_CONFIG"; then
		log_warn "Custom 'Host github.com' entry already exists in ${SSH_CONFIG}; leaving it untouched to preserve user SSH routing."
	else
		log_info "Appending hyprvibe SSH block to ${SSH_CONFIG}."
		if [[ -s "$SSH_CONFIG" ]]; then
			printf '\n%s\n' "$block" >> "$SSH_CONFIG"
		else
			printf '%s\n' "$block" >> "$SSH_CONFIG"
		fi
		chmod 600 "$SSH_CONFIG"
		log_success "Added hyprvibe SSH block to ${SSH_CONFIG}."
	fi
}

check_ssh_agent_status() {
	if [[ -z "${SSH_AUTH_SOCK:-}" ]] || ! command -v ssh-add >/dev/null 2>&1; then
		log_info "No active ssh-agent detected; passphrase will be requested on first git push/pull."
		return 0
	fi
	if ssh-add -l >/dev/null 2>&1; then
		log_success "SSH agent already has loaded identities."
	else
		log_info "SSH agent is running with no loaded keys; AddKeysToAgent will cache ${GITHUB_KEY} on first use."
	fi
}

confirm_github_key_added() {
	local answer
	while true; do
		if ! read_from_tty "Have you added the SSH key to your GitHub account? [y/N]: " answer; then
			log_error "Interactive input is required to confirm SSH key upload."
			return 1
		fi

		case "${answer,,}" in
			y|yes)
				return 0
				;;
			n|no|"")
				log_warn "Skipping key verification. Remember to add the SSH key to GitHub (Settings -> SSH and GPG keys) before pushing."
				return 0
				;;
			*)
				log_warn "Please answer yes or no."
				;;
		esac
	done
}

_url_encode_cred() {
	# Pure-bash percent-encoder (never exposes tokens in external process argv)
	local s="$1" out="" i ch
	for (( i = 0; i < ${#s}; i++ )); do
		ch="${s:i:1}"
		case "$ch" in
			%)  out+='%25' ;;
			@)  out+='%40' ;;
			:)  out+='%3A' ;;
			/)  out+='%2F' ;;
			'#') out+='%23' ;;
			'?') out+='%3F' ;;
			'&') out+='%26' ;;
			+)  out+='%2B' ;;
			' ') out+='%20' ;;
			*)  out+="$ch" ;;
		esac
	done
	printf '%s' "$out"
}

setup_https_permanent_auth() {
	log_phase "GitHub Permanent HTTPS Login"
	require_command git || return 1

	local pad=""
	pad="$(ui_content_pad)"
	local gh_user="" gh_token=""
	while [[ -z "$gh_user" ]]; do
		if ! read_from_tty "${pad}Enter your GitHub username: " gh_user; then
			log_error "Interactive input is required for GitHub username."
			return 1
		fi
		gh_user="${gh_user//[[:space:]]/}"
		[[ -z "$gh_user" ]] && log_warn "Username cannot be empty."
	done

	while [[ -z "$gh_token" ]]; do
		if ! read_secret_from_tty "Enter your GitHub Personal Access Token (HTTPS password): " gh_token; then
			log_error "Interactive input is required for GitHub token/password."
			return 1
		fi
		[[ -z "$gh_token" ]] && log_warn "Token/password cannot be empty."
	done

	# Configure permanent git credential store (~/.git-credentials, mode 600)
	local cred_file="${HOME}/.git-credentials"
	local encoded_user encoded_token
	encoded_user="$(_url_encode_cred "$gh_user")"
	encoded_token="$(_url_encode_cred "$gh_token")"

	touch "$cred_file"
	chmod 600 "$cred_file"

	local tmp_cred
	tmp_cred="$(mktemp)"
	chmod 600 "$tmp_cred"
	grep -vE '^https://[^@]+@github\.com/?$' "$cred_file" > "$tmp_cred" 2>/dev/null || true
	printf 'https://%s:%s@github.com\n' "$encoded_user" "$encoded_token" >> "$tmp_cred"
	mv -f "$tmp_cred" "$cred_file"
	chmod 600 "$cred_file"

	git config --global credential.helper store
	git config --global credential.https://github.com.username "$gh_user"

	log_success "Saved permanent GitHub HTTPS credentials in ${cred_file} (chmod 600)."
}

setup_ssh_auth() {
	log_phase "SSH Key Setup"

	if ! command -v ssh-keygen >/dev/null 2>&1; then
		log_info "ssh-keygen not found; installing openssh..."
		sudo pacman -S --needed --noconfirm openssh || {
			log_error "Failed to install openssh."
			return 1
		}
	fi

	require_command ssh-keygen || return 1
	require_command cat || return 1
	require_command awk || return 1

	ensure_ssh_dir
	generate_key_if_missing "$GITHUB_KEY" "github" "GitHub" || return 1
	write_ssh_config
	check_ssh_agent_status

	local show_res=0
	show_public_keys_if_requested || show_res=$?
	case "$show_res" in
		0)
			confirm_github_key_added || return 1
			;;
		10)
			;;
		*)
			return 1
			;;
	esac

	log_success "GitHub SSH setup complete."
}

main() {
	setup_colors

	local auth_method=""
	while (( $# > 0 )); do
		case "$1" in
			--method)
				auth_method="${2:-}"
				shift 2
				;;
			--method=*)
				auth_method="${1#*=}"
				shift
				;;
			*)
				shift
				;;
		esac
	done

	if [[ -z "$auth_method" ]]; then
		local choice=""
		if ui_gum_choose "Choose permanent GitHub authentication method:" choice \
			"SSH Key (ed25519 + ~/.ssh/config)" \
			"HTTPS Login (GitHub username + Personal Access Token / password)"; then
			if [[ "$choice" == "2" ]]; then
				auth_method="https"
			else
				auth_method="ssh"
			fi
		else
			log_info "GitHub authentication cancelled."
			return 0
		fi
	fi

	case "$auth_method" in
		ssh)
			setup_ssh_auth || exit 1
			;;
		https)
			setup_https_permanent_auth || exit 1
			;;
		*)
			log_error "Unknown GitHub auth method: ${auth_method} (expected ssh or https)"
			exit 1
			;;
	esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
	main "$@"
fi
