#!/usr/bin/with-contenv bashio
# shellcheck shell=bash
set -e
set -o pipefail

# ---------------------------------------------------------------------------
# Persistent locations (everything under /data survives add-on restarts/updates)
# ---------------------------------------------------------------------------
export HOME="/data/home"                 # persists Claude Code auth at ~/.claude
export T3CODE_HOME="/data/t3code"        # persists projects/threads/auth/settings
export XDG_CONFIG_HOME="/data/.config"
export XDG_CACHE_HOME="/data/.cache"

# T3 drives `claude --dangerously-skip-permissions`; Claude Code refuses that flag
# as root unless IS_SANDBOX=1 (its documented container escape hatch). The add-on
# runs as root inside an isolated container reached only through HA ingress.
export IS_SANDBOX=1

# Chrome refuses its sandbox as UID 0 ("Running as root without --no-sandbox is not
# supported", crbug.com/638180), and T3 0.1.0 misreports that as an AppArmor block
# telling you to run `t3 browser setup` (pingdotgg/t3code#18938), which can't fix it.
# T3's documented switch for hosts that can't sandbox makes it pass --no-sandbox.
export T3CODE_SERVER_BROWSER_SANDBOX=0

# Optional long-lived Claude Code auth (from `claude setup-token`). Exported before
# t3 serve starts so every claude subprocess inherits it. Preferred over a copied
# browser login: no refresh-token rotation, so it can't be orphaned by another
# install sharing the same login.
CLAUDE_TOKEN="$(bashio::config 'claude_oauth_token' '')"
if [ -n "${CLAUDE_TOKEN}" ] && [ "${CLAUDE_TOKEN}" != "null" ]; then
    export CLAUDE_CODE_OAUTH_TOKEN="${CLAUDE_TOKEN}"
    bashio::log.info "Using claude_oauth_token from add-on config for Claude Code auth."
fi

UPSTREAM_PORT=3774                        # loopback t3 serve
PROXY_PORT=3773                           # ingress_port (HA connects here)
BEARER_FILE="${T3CODE_HOME}/.ingress-bearer"
export T3_UPSTREAM_PORT="${UPSTREAM_PORT}"
export T3_PROXY_PORT="${PROXY_PORT}"
export T3_BEARER_FILE="${BEARER_FILE}"

init_dirs() {
    bashio::log.info "Preparing persistent directories under /data..."
    mkdir -p "${HOME}/.claude" "${T3CODE_HOME}/userdata" \
        "${XDG_CONFIG_HOME}" "${XDG_CACHE_HOME}"
    chmod 700 "${HOME}/.claude" 2>/dev/null || true
}

# Seed the shipped default settings.json ONLY on first run. It forces the Claude
# provider + a Claude text-generation model so threads and auto-title/branch-name
# generation never fall back to the (uninstalled) codex model. On later runs the
# user's own GUI edits to settings.json are left untouched.
seed_settings() {
    local target="${T3CODE_HOME}/userdata/settings.json"
    if [ -f "${target}" ]; then
        bashio::log.info "Existing T3 settings.json found — leaving it as-is."
        return
    fi
    local model effort
    model="$(bashio::config 'claude_model' 'claude-opus-4-8')"
    effort="$(bashio::config 'claude_effort' 'high')"
    bashio::log.info "Seeding default T3 settings.json (model=${model}, effort=${effort})..."
    jq --arg m "${model}" --arg e "${effort}" \
        '.textGenerationModelSelection.model=$m
         | .textGenerationModelSelection.options=[{"id":"effort","value":$e}]' \
        /opt/t3code/default-settings.json > "${target}"
}

# Install bundled Claude skills (e.g. spawn-project-t3) into ~/.claude/skills.
# Shipped with the add-on; refreshed on every start (user's own skills untouched).
install_skills() {
    local src="/opt/t3code/skills"
    [ -d "${src}" ] || return
    mkdir -p "${HOME}/.claude/skills"
    # Purge retired bundled skills from the persistent dir (cp never deletes).
    rm -rf "${HOME}/.claude/skills/spawn-project-t3"
    cp -a "${src}/." "${HOME}/.claude/skills/"
    find "${HOME}/.claude/skills" -name '*.sh' -exec chmod +x {} \; 2>/dev/null || true
    bashio::log.info "Bundled Claude skills installed to ~/.claude/skills."
}

install_persistent_packages() {
    local apt_pkgs legacy_pkgs npm_pkgs
    apt_pkgs="$(bashio::config 'persistent_apt_packages | join(" ")' 2>/dev/null || echo '')"
    # persistent_apk_packages is the pre-0.5.0 (Alpine) name. Still accepted so
    # existing configs keep validating; the names are now apt package names.
    legacy_pkgs="$(bashio::config 'persistent_apk_packages | join(" ")' 2>/dev/null || echo '')"
    if [ -n "${legacy_pkgs}" ] && [ "${legacy_pkgs}" != "null" ]; then
        bashio::log.warning "persistent_apk_packages is deprecated (this add-on is Debian-based since 0.5.0) — please rename it to persistent_apt_packages."
        apt_pkgs="${apt_pkgs} ${legacy_pkgs}"
    fi
    npm_pkgs="$(bashio::config 'persistent_npm_packages | join(" ")' 2>/dev/null || echo '')"
    apt_pkgs="$(echo "${apt_pkgs}" | tr -s ' ' | sed 's/^ *//;s/ *$//')"
    if [ -n "${apt_pkgs}" ] && [ "${apt_pkgs}" != "null" ]; then
        bashio::log.info "Installing persistent apt packages: ${apt_pkgs}"
        # shellcheck disable=SC2086
        (apt-get update && apt-get install -y --no-install-recommends ${apt_pkgs}) \
            || bashio::log.warning "Some apt packages failed."
        rm -rf /var/lib/apt/lists/*
    fi
    if [ -n "${npm_pkgs}" ] && [ "${npm_pkgs}" != "null" ]; then
        bashio::log.info "Installing persistent npm packages: ${npm_pkgs}"
        # shellcheck disable=SC2086
        npm install -g ${npm_pkgs} || bashio::log.warning "Some npm packages failed."
    fi
}

# T3 labels the environment from PRETTY_HOSTNAME in /etc/machine-info, then the
# hostname (here the Supervisor's "dcc88dd2-t3code"). The container filesystem is
# rebuilt on every update, so write it on each start, before t3 serve reads it.
set_environment_label() {
    local label
    label="$(bashio::config 'environment_label' 'Home Assistant')"
    label="${label//[\"\\$\`]/}"
    if [ -z "${label}" ] || [ "${label}" = "null" ]; then
        rm -f /etc/machine-info
        bashio::log.info "No environment_label set; T3 will use the hostname."
        return
    fi
    printf 'PRETTY_HOSTNAME="%s"\n' "${label}" > /etc/machine-info
    bashio::log.info "T3 environment label: ${label}"
}

start_t3() {
    bashio::log.info "Starting T3 Code server on loopback :${UPSTREAM_PORT}..."
    t3 serve \
        --host 127.0.0.1 \
        --port "${UPSTREAM_PORT}" \
        --base-dir "${T3CODE_HOME}" \
        --no-browser &
    T3_PID=$!
}

wait_for_t3() {
    bashio::log.info "Waiting for T3 Code server to come up..."
    # --max-time bounds each probe: a request that connects during t3's boot
    # (e.g. mid-migration on first start after an update) can otherwise hang
    # forever, wedging startup before the proxy/tailscale ever launch.
    for _ in $(seq 1 60); do
        if curl -fsS --max-time 2 -o /dev/null "http://127.0.0.1:${UPSTREAM_PORT}/api/auth/session"; then
            bashio::log.info "T3 Code server is up."
            return 0
        fi
        sleep 1
    done
    bashio::log.error "T3 Code server did not become ready in time."
    return 1
}

# Mint a full-scope bearer for the ingress proxy to inject. Revoke any prior
# ha-ingress session first so restarts don't pile up dead sessions.
mint_bearer() {
    bashio::log.info "Minting ingress session token..."
    local sid
    for sid in $(t3 auth session list --base-dir "${T3CODE_HOME}" --json 2>/dev/null \
        | jq -r '.[] | select(.client.label=="ha-ingress") | .sessionId' 2>/dev/null); do
        t3 auth session revoke "${sid}" --base-dir "${T3CODE_HOME}" >/dev/null 2>&1 || true
    done
    local token
    token="$(t3 auth session issue \
        --base-dir "${T3CODE_HOME}" \
        --ttl 3650d \
        --label ha-ingress \
        --json 2>/dev/null | jq -r '.token')"
    if [ -z "${token}" ] || [ "${token}" = "null" ]; then
        bashio::log.error "Failed to mint ingress session token."
        return 1
    fi
    umask 077
    printf '%s' "${token}" > "${BEARER_FILE}"
    bashio::log.info "Ingress session token written to ${BEARER_FILE}."
}

start_proxy() {
    bashio::log.info "Starting ingress proxy on :${PROXY_PORT}..."
    node /opt/t3code/proxy.mjs &
    PROXY_PID=$!
}

# Optional tailnet access. When tailscale_authkey is set, join the tailnet and
# `tailscale serve` the T3 server over HTTPS. Tailnet clients use T3's native
# pairing; the ingress path is unaffected (both proxy to the same loopback t3 serve).
#
# Kernel mode (default since 0.7.11) gives the container a real tailscale0 interface
# plus MagicDNS, so the T3 server and agent processes can reach other tailnet nodes:
# linking other T3 environments, messaging their threads, the provider hub. The
# userspace fallback (tailscale_userspace: true, or no /dev/net/tun) is inbound-only:
# nothing but tailscaled itself can dial out to the tailnet or resolve *.ts.net.
start_tailscale() {
    local authkey hostname mode
    authkey="$(bashio::config 'tailscale_authkey' '')"
    hostname="$(bashio::config 'tailscale_hostname' 't3code-ha')"
    if [ -z "${authkey}" ] || [ "${authkey}" = "null" ]; then
        bashio::log.info "Tailscale disabled (set tailscale_authkey to enable tailnet access)."
        return
    fi
    mode="tun"
    if bashio::config.true 'tailscale_userspace'; then
        mode="userspace"
    elif [ ! -c /dev/net/tun ]; then
        bashio::log.warning "/dev/net/tun is missing; falling back to userspace Tailscale (inbound-only)."
        mode="userspace"
    fi
    mkdir -p /data/tailscale /var/run/tailscale
    if [ "${mode}" = "tun" ]; then
        bashio::log.info "Starting tailscaled (kernel networking, tailscale0)..."
        tailscaled \
            --state=/data/tailscale/tailscaled.state \
            --socket=/var/run/tailscale/tailscaled.sock \
            >> /data/tailscale/tailscaled.log 2>&1 &
    else
        bashio::log.info "Starting tailscaled (userspace networking)..."
        tailscaled \
            --tun=userspace-networking \
            --state=/data/tailscale/tailscaled.state \
            --socket=/var/run/tailscale/tailscaled.sock \
            >> /data/tailscale/tailscaled.log 2>&1 &
    fi
    TAILSCALED_PID=$!
    # Wait for the daemon socket.
    for _ in $(seq 1 30); do
        [ -S /var/run/tailscale/tailscaled.sock ] && break
        sleep 0.5
    done
    bashio::log.info "Joining tailnet as '${hostname}'..."
    local up_ok=false
    if [ "${mode}" = "tun" ]; then
        # accept-dns off: letting tailscaled own /etc/resolv.conf broke HA names.
        # Its forwarder doesn't go through Docker's embedded DNS, so every
        # *.local.hass.io name came back as 172.30.32.1. setup_split_dns sends only
        # tailnet names to MagicDNS instead. netfilter off: the image has no
        # iptables, and the only non-loopback listener is the ingress proxy, which
        # rejects non-Supervisor sources.
        tailscale up --authkey="${authkey}" --hostname="${hostname}" \
            --accept-dns=false --netfilter-mode=off && up_ok=true
    else
        tailscale up --authkey="${authkey}" --hostname="${hostname}" --accept-dns=false && up_ok=true
    fi
    if [ "${up_ok}" != "true" ]; then
        bashio::log.warning "tailscale up failed; continuing ingress-only."
        return
    fi
    tailscale serve --bg --https=443 "http://127.0.0.1:${UPSTREAM_PORT}" || \
        bashio::log.warning "tailscale serve failed; tailnet access unavailable."
    local ts_url
    ts_url="$(tailscale status --json 2>/dev/null | jq -r '.Self.DNSName // empty' | sed 's/\.$//')"
    [ -n "${ts_url}" ] && bashio::log.info "Tailnet access: https://${ts_url}/ (pair a client with a T3 pairing link)."
    if [ "${mode}" = "tun" ]; then
        setup_split_dns "${ts_url}"
    fi
}

# Split DNS for kernel mode. Docker's embedded resolver (127.0.0.11, search
# local.hass.io) keeps answering everything, which covers homeassistant, add-on
# hostnames and the internet. Only the tailnet's MagicDNS suffix goes to
# 100.100.100.100, which tailscaled serves even with accept-dns off. A local
# dnsmasq on 127.0.0.53 does the split, because glibc can't route by domain.
# If anything fails, the original resolv.conf stays in place: tailnet traffic
# by 100.x address still works, only *.ts.net names won't resolve.
setup_split_dns() {
    local ts_url="$1" suffix orig
    suffix="$(tailscale status --json 2>/dev/null \
        | jq -r '.MagicDNSSuffix // .CurrentTailnet.MagicDNSSuffix // empty')"
    [ -n "${suffix}" ] || suffix="ts.net"
    if ! command -v dnsmasq >/dev/null 2>&1; then
        bashio::log.warning "dnsmasq missing; tailnet names (*.${suffix}) won't resolve."
        return
    fi
    if ! dnsmasq --conf-file=/dev/null --listen-address=127.0.0.53 --bind-interfaces \
        --port=53 --no-resolv --no-hosts --cache-size=1000 \
        --server="/${suffix}/100.100.100.100" --server=127.0.0.11 \
        --user=nobody --group=nogroup --pid-file=/var/run/dnsmasq.pid; then
        bashio::log.warning "dnsmasq failed to start; tailnet names (*.${suffix}) won't resolve."
        return
    fi
    # /etc/resolv.conf is a bind mount: rewrite it in place, never rename over it.
    orig="$(cat /etc/resolv.conf)"
    { printf 'nameserver 127.0.0.53\n'; printf '%s\n' "${orig}" | grep -v '^nameserver'; } > /tmp/resolv.split
    cat /tmp/resolv.split > /etc/resolv.conf
    if getent hosts homeassistant >/dev/null 2>&1 \
        && { [ -z "${ts_url}" ] || getent hosts "${ts_url}" >/dev/null 2>&1; }; then
        bashio::log.info "Split DNS ready: *.${suffix} via MagicDNS, everything else via Docker DNS."
    else
        bashio::log.warning "Split DNS check failed; restoring Docker DNS (tailnet names won't resolve)."
        printf '%s\n' "${orig}" > /etc/resolv.conf
        kill "$(cat /var/run/dnsmasq.pid 2>/dev/null)" 2>/dev/null || true
    fi
}

cleanup() {
    bashio::log.info "Shutting down..."
    kill "${T3_PID}" "${PROXY_PID}" "${TAILSCALED_PID:-}" 2>/dev/null || true
}

main() {
    bashio::log.info "Initializing T3 Code add-on..."
    init_dirs
    seed_settings
    install_skills
    install_persistent_packages
    set_environment_label
    start_t3
    wait_for_t3
    mint_bearer
    start_tailscale
    start_proxy
    trap cleanup EXIT INT TERM

    bashio::log.info "T3 Code is ready — open it from the Home Assistant sidebar."
    # Exit (and let HA restart the add-on) if either child dies.
    wait -n "${T3_PID}" "${PROXY_PID}"
    bashio::log.warning "A child process exited; stopping add-on."
}

main "$@"
