#!/usr/bin/env bash
# Checks the plugin packaging in this repo. Needs bash, git and jq only.
set -euo pipefail
cd "$(dirname "$0")/.."
fail=0
err() { echo "FAIL: $*"; fail=1; }

# 1. Every tracked JSON file parses.
while IFS= read -r f; do
  jq -e . "$f" >/dev/null 2>&1 || err "$f is not valid JSON"
done < <(git ls-files '*.json')

# 2. Grok Build / Cursor manifest: name is kebab-case, paths are relative and exist.
m=.cursor-plugin/plugin.json
name=$(jq -r '.name // ""' "$m")
[[ "$name" =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]] || err "$m name '$name' is not lowercase kebab-case"
[ -n "$(jq -r '.description // ""' "$m")" ] || err "$m has no description"
for key in logo skills mcpServers; do
  p=$(jq -r --arg k "$key" '.[$k] // "" | if type == "string" then . else "" end' "$m")
  [ -z "$p" ] && continue
  case "$p" in
    http://*|https://*) continue ;;
    /*|*..*) err "$m $key path '$p' must be relative with no '..'" ;;
  esac
  [ -e "$p" ] || err "$m $key path '$p' does not exist"
done

# 3. Every skill has frontmatter whose name matches its folder, and a description.
for d in skills/*/; do
  s="${d}SKILL.md"
  [ -f "$s" ] || { err "$d has no SKILL.md"; continue; }
  [ "$(head -n 1 "$s")" = "---" ] || { err "$s has no frontmatter"; continue; }
  fm=$(awk 'NR > 1 && /^---$/ { exit } NR > 1 { print }' "$s")
  sname=$(printf '%s\n' "$fm" | sed -n 's/^name:[[:space:]]*//p' | head -n 1)
  [ "$sname" = "$(basename "$d")" ] || err "$s name '$sname' does not match its folder"
  printf '%s\n' "$fm" | grep -q '^description:[[:space:]]*[^[:space:]]' || err "$s has no description"
done

# 4. The MCP server address is the same everywhere it is declared, and is https.
urls=$(for f in mcp.json plugins/mandible/.mcp.json gemini-extension.json; do
  [ -f "$f" ] && jq -r '.mcpServers // {} | to_entries[] | .value | (.url // .httpUrl // empty)' "$f"
done | sort -u)
[ "$(printf '%s\n' "$urls" | grep -c .)" = "1" ] || err "MCP server address differs between config files: $(echo $urls)"
case "$urls" in https://*) ;; *) err "MCP server address is not https" ;; esac

# 5. Nothing executable ships in the plugin: no hooks, no stdio servers.
[ ! -e hooks ] || err "hooks/ is not expected in this plugin"
for f in mcp.json plugins/mandible/.mcp.json; do
  [ -f "$f" ] || continue
  [ "$(jq '[.mcpServers[] | select(has("command"))] | length' "$f")" = "0" ] || err "$f declares a local command server"
done

[ "$fail" = "0" ] && echo "plugin checks passed"
exit "$fail"
