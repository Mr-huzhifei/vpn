#!/bin/sh

# Start fail2ban; prefer the new variable while preserving the legacy override.
if [ "${HUZF_ENABLE_FAIL2BAN:-${XUI_ENABLE_FAIL2BAN:-false}}" = "true" ]; then
  fail2ban-client -x start
fi

# Run huzf
exec /app/huzf
