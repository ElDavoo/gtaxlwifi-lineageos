#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# usage: say.sh NAME TEXT   - TEXT as a commit status NAME of this run's commit. It can be read while the job still runs, its log cannot
[ -n "${STATUS_TOKEN:-}" ] || exit 0
d=$(printf %s "$2" | tr -d '"\\' | tr '\t\r\n' '   ' | cut -c1-135)
printf 'header = "Authorization: Bearer %s"\n' "$STATUS_TOKEN" | curl -sf -K - -o /dev/null -X POST "https://api.github.com/repos/$GITHUB_REPOSITORY/statuses/$GITHUB_SHA" -d "{\"state\":\"pending\",\"context\":\"$1\",\"description\":\"$d\"}" || true
