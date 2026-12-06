#!/usr/bin/env bash
set -euo pipefail

send_tele() {
    if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
        echo "send_tele can only be executed inside GitHub Actions." >&2
        return 1
    fi

    local message="${1:-}"
    local token="${TELE_TOKEN:-}"
    local chat_id="${TELE_GROUP:-}"
    local thread_id="${TELE_THREAD_ID:-}"

    if [[ -z "$token" || -z "$chat_id" ]]; then
        echo "Telegram secrets not set; skipping error notification."
        return 0
    fi

    if [[ -z "$message" ]]; then
        echo "Message is empty; skipping Telegram notification." >&2
        return 1
    fi

    if (( ${#message} > 3900 )); then
        message="${message:0:3890}... [truncated]"
    fi

    local curl_args=(
        -fsSL
        --retry 3
        --retry-delay 2
        --retry-all-errors
        --max-time 15
        -X POST "https://api.telegram.org/bot${token}/sendMessage"
        --data-urlencode "chat_id=${chat_id}"
        --data-urlencode "text=${message}"
    )

    if [[ -n "$thread_id" ]]; then
        curl_args+=(--data-urlencode "message_thread_id=${thread_id}")
    fi

    curl "${curl_args[@]}" >/dev/null
    echo "Telegram notification sent."
}