#!/usr/bin/env bash
set -euo pipefail

send_telegram_nofitication() {

    local messenger="${1:-}"
    local bot_token="${TELE_BOTKEYS:-}"
    local bot_chats="${TELE_BOTCHAT:-}"
    local bot_topic="${TELE_BOTPOOL:-}"

    if [[ -z "$bot_token" || -z "$bot_chats" ]]; then
        echo "Telegram secrets not set; skipping error notification."
        return 0
    fi

    if [[ -z "$messenger" ]]; then
        echo "Message is empty; skipping Telegram notification." >&2
        return 1
    fi

    if (( ${#messenger} > 3900 )); then
        messenger="${messenger:0:3890}... [truncated]"
    fi

    local curl_args=(
        -fsSL
        --retry 3
        --retry-delay 2
        --retry-all-errors
        --max-time 15
        -X POST "https://api.telegram.org/bot${bot_token}/sendMessage"
        --data-urlencode "chat_id=${bot_chats}"
        --data-urlencode "text=${messenger}"
    )

    if [[ -n "$bot_topic" ]]; then
        curl_args+=(--data-urlencode "message_thread_id=${bot_topic}")
    fi

    curl "${curl_args[@]}" >/dev/null
    echo "Telegram notification sent."
}