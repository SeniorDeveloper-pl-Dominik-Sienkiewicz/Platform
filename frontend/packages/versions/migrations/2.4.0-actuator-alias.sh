# shellcheck shell=bash
# Platform 2.4.0 usunęła alias libs.boot.starter.actuator na rzecz bezwersyjnej współrzędnej z BOM-u.
describe() { echo "replace libs.boot.starter.actuator with org.springframework.boot:spring-boot-starter-actuator"; }
touches() {
  local file
  for file in backend/build.gradle.kts backend/*/build.gradle.kts; do
    [[ -f "$file" ]] && grep -q 'libs\.boot\.starter\.actuator' "$file" && echo "$file"
  done
  return 0
}
detect() {
  [[ -n "$(touches)" ]] && return 0
  return 1
}
apply() {
  local file
  while IFS= read -r file; do
    [[ -f "$file" ]] || continue
    python3 - "$file" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
updated = re.sub(r'\(\s*libs\.boot\.starter\.actuator\s*\)', '("org.springframework.boot:spring-boot-starter-actuator")', text)
if updated != text:
    p.write_text(updated, encoding="utf-8")
PY
  done < <(touches)
}
