#!/usr/bin/env bash
# install.sh - install agents/, skills/, and HARNESS.md into target host config directories
# Collision-safe: preflights every target path and refuses to overwrite without --force.
# Prune is manifest-scoped: it only removes files this installer recorded writing,
# so personal agents and skills sharing the destination are never touched.
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

available_profiles() {
  local file name
  for file in "$SRC"/providers/*.md; do
    [ -f "$file" ] || continue
    name="${file##*/}"
    name="${name%.md}"
    case "$name" in
      ''|[!a-z0-9]*|*[!a-z0-9-]*) continue ;;
    esac
    printf '%s\n' "$name"
  done | LC_ALL=C sort | paste -sd ' ' -
}

usage() {
  cat <<'EOF'
usage: install.sh [--force] [--prune] [--verify | --doctor] [--profile NAME | --profile-file PATH | --providers LIST] [--target TARGETS] [--pm TRACKER]

Installs agents/, skills/, AGENTS.md (as HARNESS.md), PROVIDERS.md, NOTICE, and LICENSE into
the selected host target(s) (default: opencode at ${OPENCODE_CONFIG:-$HOME/.config/opencode}),
and records every installed path in <dest>/.harness-manifest.

options:
  --profile NAME       bind providers/NAME.md (also --profile=NAME; default: previous binding, else tri)
  --profile-file PATH  bind an external profile file (also --profile-file=PATH; mutually exclusive with --profile and --providers)
  --providers LIST     compose fixed model policy with connection preferences: antigravity, codex, claude, opencode
                       (also --providers=LIST; claudeAgent is accepted as an alias for claude; mutually exclusive with --profile and --profile-file)
  --target TARGETS     comma-separated host targets: opencode, codex, antigravity, claude, or all
                       (also --target=TARGETS; default: opencode; antigravity installs standalone
                       ${ANTIGRAVITY_CONFIG:-$HOME/.gemini/config} plus any T3 Code instances under
                       ${T3_USERDATA_DIR:-$HOME/.t3/userdata}/providers/antigravity/*/config, sharing
                       the standalone root's profile binding on refresh)
  --pm TRACKER         backlog tracker for deferred council findings: github, auto, linear, jira, or none
                       (also --pm=TRACKER; default: previous binding, else a one-time prompt on a TTY,
                       else github); rendered as backlog_tracker: in PROVIDERS.md
  --verify             check installed target health (manifest, required files, instruction wiring,
                       and shared state) without modifying the destination
  --doctor             alias for --verify
  --force              overwrite files that already exist in the destination
  --prune              remove files recorded in a previous .harness-manifest that
                       this run no longer produces; files the installer never wrote
                       are never touched
  -h, --help           show this help and exit

Without --force, any existing target file aborts the install with exit 1
before anything is copied.
EOF
  printf '\navailable profiles: %s\n' "$(available_profiles)"
}

unknown_target() {
  printf 'install.sh: unknown target: %s (available: opencode codex antigravity claude all)\n' "$1" >&2
  exit 2
}

unknown_pm() {
  printf 'install.sh: unknown --pm value: %s (expected auto|github|linear|jira|none)\n' "$1" >&2
  exit 2
}

valid_pm() {
  case "$1" in
    auto|github|linear|jira|none) return 0 ;;
  esac
  return 1
}

prompt_pm() {
  local answer=""
  printf 'Backlog tracker [github/auto/linear/jira/none] (github): ' >&2
  IFS= read -r answer || answer=""
  answer="${answer#"${answer%%[![:space:]]*}"}"
  answer="${answer%"${answer##*[![:space:]]}"}"
  [ -n "$answer" ] || answer=github
  valid_pm "$answer" || unknown_pm "$answer"
  pm_arg="$answer"
}

unknown_provider() {
  printf 'install.sh: unknown provider in --providers: %s (available: antigravity codex claude opencode)\n' "$1" >&2
  exit 2
}

parse_providers_list() {
  local raw="$1"
  local tok p
  local has_agy=0 has_cdx=0 has_cld=0 has_oc=0
  local out=""
  case "$raw" in
    ''|,*|*,|*,,*) return 1 ;;
  esac
  local OLD_IFS="$IFS"
  IFS=','
  set -f
  for tok in $raw; do
    case "$tok" in
      antigravity) has_agy=1 ;;
      codex)       has_cdx=1 ;;
      claude|claudeAgent) has_cld=1 ;;
      opencode)    has_oc=1 ;;
      *)
        IFS="$OLD_IFS"
        set +f
        PARSED_BAD_PROVIDER="$tok"
        return 1
        ;;
    esac
  done
  IFS="$OLD_IFS"
  set +f
  for p in antigravity claude codex opencode; do
    case "$p" in
      antigravity) [ "$has_agy" -eq 1 ] || continue ;;
      claude)      [ "$has_cld" -eq 1 ] || continue ;;
      codex)       [ "$has_cdx" -eq 1 ] || continue ;;
      opencode)    [ "$has_oc" -eq 1 ] || continue ;;
    esac
    if [ -n "$out" ]; then
      out="$out,$p"
    else
      out="$p"
    fi
  done
  [ -n "$out" ] || return 1
  PARSED_PROVIDERS="$out"
  return 0
}

force=0
prune=0
verify_mode=0
pf_token_file=""
sr_token_file=""
preflight_only=0
if [ -n "${HARNESS_PREFLIGHT_TOKEN_FILE:-}" ] && [ -n "${HARNESS_PREFLIGHT_TOKEN:-}" ] &&
   [ -f "$HARNESS_PREFLIGHT_TOKEN_FILE" ] && [ ! -L "$HARNESS_PREFLIGHT_TOKEN_FILE" ] &&
   [ "$(cat "$HARNESS_PREFLIGHT_TOKEN_FILE" 2>/dev/null || true)" = "$HARNESS_PREFLIGHT_TOKEN" ]; then
  preflight_only=1
fi
unset HARNESS_PREFLIGHT_TOKEN_FILE HARNESS_PREFLIGHT_TOKEN HARNESS_INTERNAL_PREFLIGHT
agy_single_root=0
if [ -n "${HARNESS_AGY_SINGLE_ROOT_FILE:-}" ] && [ -n "${HARNESS_AGY_SINGLE_ROOT:-}" ] &&
   [ -f "$HARNESS_AGY_SINGLE_ROOT_FILE" ] && [ ! -L "$HARNESS_AGY_SINGLE_ROOT_FILE" ] &&
   [ "$(cat "$HARNESS_AGY_SINGLE_ROOT_FILE" 2>/dev/null || true)" = "$HARNESS_AGY_SINGLE_ROOT" ]; then
  agy_single_root=1
fi
unset HARNESS_AGY_SINGLE_ROOT_FILE HARNESS_AGY_SINGLE_ROOT
profile=tri
profile_given=0
profile_file_arg=""
profile_file_given=0
providers_arg=""
providers_given=0
target_arg="opencode"
target_given=0
pm_arg=""
pm_given=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --force) force=1 ;;
    --prune) prune=1 ;;
    --verify|--doctor) verify_mode=1 ;;
    --profile)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then usage >&2; exit 2; fi
      profile_given=1
      profile="$2"
      shift
      ;;
    --profile=*)
      profile="${1#--profile=}"
      [ -n "$profile" ] || { usage >&2; exit 2; }
      profile_given=1
      ;;
    --profile-file)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then usage >&2; exit 2; fi
      profile_file_given=1
      profile_file_arg="$2"
      shift
      ;;
    --profile-file=*)
      profile_file_arg="${1#--profile-file=}"
      [ -n "$profile_file_arg" ] || { usage >&2; exit 2; }
      profile_file_given=1
      ;;
    --providers)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then unknown_provider ""; fi
      case "$2" in
        ''|,*|*,|*,,*) unknown_provider "$2" ;;
      esac
      if [ "$providers_given" -eq 1 ]; then
        providers_arg="$providers_arg,$2"
      else
        providers_arg="$2"
      fi
      providers_given=1
      shift
      ;;
    --providers=*)
      p_val="${1#--providers=}"
      case "$p_val" in
        ''|,*|*,|*,,*) unknown_provider "$p_val" ;;
      esac
      if [ "$providers_given" -eq 1 ]; then
        providers_arg="$providers_arg,$p_val"
      else
        providers_arg="$p_val"
      fi
      providers_given=1
      ;;
    --target)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then unknown_target ""; fi
      case "$2" in
        ''|,*|*,|*,,*) unknown_target "$2" ;;
      esac
      if [ "$target_given" -eq 1 ]; then
        target_arg="$target_arg,$2"
      else
        target_arg="$2"
      fi
      target_given=1
      shift
      ;;
    --target=*)
      t_val="${1#--target=}"
      case "$t_val" in
        ''|,*|*,|*,,*) unknown_target "$t_val" ;;
      esac
      if [ "$target_given" -eq 1 ]; then
        target_arg="$target_arg,$t_val"
      else
        target_arg="$t_val"
      fi
      target_given=1
      ;;
    --pm)
      if [ "$#" -lt 2 ]; then unknown_pm ""; fi
      valid_pm "$2" || unknown_pm "$2"
      pm_arg="$2"
      pm_given=1
      shift
      ;;
    --pm=*)
      pm_arg="${1#--pm=}"
      valid_pm "$pm_arg" || unknown_pm "$pm_arg"
      pm_given=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [ $((profile_given + profile_file_given + providers_given)) -gt 1 ]; then
  usage >&2
  exit 2
fi

if [ "$providers_given" -eq 1 ]; then
  PARSED_BAD_PROVIDER=""
  PARSED_PROVIDERS=""
  if ! parse_providers_list "$providers_arg"; then
    unknown_provider "${PARSED_BAD_PROVIDER:-$providers_arg}"
  fi
  providers_arg="$PARSED_PROVIDERS"
fi

if [ "$verify_mode" -eq 1 ] && [ "$target_given" -eq 0 ]; then
  discovered_targets=""
  for cand in opencode codex antigravity claude; do
    cand_has=0
    case "$cand" in
      opencode)    cand_dir="${OPENCODE_CONFIG-${HOME:-}/.config/opencode}" ;;
      codex)       cand_dir="${CODEX_HOME-${HOME:-}/.codex}" ;;
      antigravity) cand_dir="${ANTIGRAVITY_CONFIG-${HOME:-}/.gemini/config}" ;;
      claude)      cand_dir="${CLAUDE_CONFIG_DIR-${HOME:-}/.claude}" ;;
    esac
    if [ -n "$cand_dir" ] && { [ -f "$cand_dir/.harness-manifest" ] || [ -f "$cand_dir/HARNESS.md" ] || [ -f "$cand_dir/skills/oneshot/SKILL.md" ]; }; then
      cand_has=1
    elif [ "$cand" = "antigravity" ]; then
      cand_t3="${T3_USERDATA_DIR:-${HOME:-}/.t3/userdata}"
      if [ -n "$cand_t3" ] && [ -d "$cand_t3/providers/antigravity" ]; then
        for cand_inst in "$cand_t3/providers/antigravity"/[!.]*; do
          [ -d "$cand_inst" ] || continue
          if [ -f "$cand_inst/config/.harness-manifest" ] || [ -f "$cand_inst/config/HARNESS.md" ] || [ -f "$cand_inst/config/skills/oneshot/SKILL.md" ]; then
            cand_has=1
            break
          fi
        done
      fi
    fi
    if [ "$cand_has" -eq 1 ]; then
      if [ -n "$discovered_targets" ]; then
        discovered_targets="$discovered_targets,$cand"
      else
        discovered_targets="$cand"
      fi
    fi
  done
  if [ -n "$discovered_targets" ]; then
    target_arg="$discovered_targets"
  fi
fi

# Parse and validate --target before touching anything.
case "$target_arg" in
  ''|,*|*,|*,,*) unknown_target "$target_arg" ;;
esac
selected_targets=()
add_target() {
  local t="$1" existing
  if [ "${#selected_targets[@]}" -gt 0 ]; then
    for existing in "${selected_targets[@]}"; do
      [ "$existing" = "$t" ] && return 0
    done
  fi
  selected_targets+=("$t")
}
OLD_IFS="$IFS"
IFS=','
set -f
for tok in $target_arg; do
  case "$tok" in
    opencode|codex|antigravity|claude)
      add_target "$tok"
      ;;
    all)
      add_target "opencode"
      add_target "codex"
      add_target "antigravity"
      add_target "claude"
      ;;
    *)
      IFS="$OLD_IFS"
      set +f
      unknown_target "$tok"
      ;;
  esac
done
IFS="$OLD_IFS"
set +f
if [ "${#selected_targets[@]}" -eq 0 ]; then
  unknown_target "$target_arg"
fi

SRC_PHYS="$(cd "$SRC" && pwd -P)"
HOME_PHYS="${HOME:-}"
if [ -n "$HOME_PHYS" ] && [ -d "$HOME_PHYS" ]; then
  HOME_PHYS="$(cd "$HOME_PHYS" && pwd -P)"
fi

# canonical_dest <path>: physical form of the path. An existing directory is
# resolved with pwd -P so every symlink is followed; a path that does not exist
# yet is resolved through its deepest existing ancestor with the remaining
# components appended, so "$PWD/agents" and a relative "../skills" compare
# against $SRC_PHYS before they exist. Interior "." segments are stripped while
# walking up; a ".." component is returned as-is and handled by the literal
# checks above.
canonical_dest() {
  local p="$1"
  local suffix=""
  local base
  local out
  while [ ! -d "$p" ]; do
    base="$(basename -- "$p")"
    case "$base" in
      .) p="$(dirname -- "$p")"; continue ;;
      ''|..|/) printf '%s%s' "$p" "$suffix"; return 0 ;;
    esac
    suffix="/$base$suffix"
    p="$(dirname -- "$p")"
  done
  out="$(cd "$p" && pwd -P)$suffix"
  case "$out" in
    //*) out="/${out#//}" ;;
  esac
  printf '%s' "$out"
}

refuse_t3_userdata() {
  if [ "$#" -ge 2 ] && [ -n "$2" ]; then
    printf 'install.sh: refusing unsafe T3 userdata directory: %s (%s)\n' "$1" "$2" >&2
  else
    printf 'install.sh: refusing unsafe T3 userdata directory: %s\n' "$1" >&2
  fi
  exit 1
}

validate_t3_userdata_dir() {
  local t3_raw="$1"
  local t3_compact t3_stripped
  t3_compact="${t3_raw//[[:space:]]/}"
  t3_compact="${t3_compact//\//}"
  if [ -z "$t3_compact" ]; then
    refuse_t3_userdata "$t3_raw"
  fi
  t3_stripped="$t3_raw"
  while [ "${t3_stripped%/}" != "$t3_stripped" ]; do
    t3_stripped="${t3_stripped%/}"
  done
  [ -n "$t3_stripped" ] || t3_stripped="/"
  case "$t3_stripped" in
    .|..|../*|*/..|*/../*) refuse_t3_userdata "$t3_raw" "a relative self or parent reference" ;;
  esac
  if [ -L "$t3_stripped" ] && [ ! -e "$t3_stripped" ]; then
    refuse_t3_userdata "$t3_raw" "dangling symlink"
  fi
  if [ -e "$t3_stripped" ] && [ ! -d "$t3_stripped" ]; then
    refuse_t3_userdata "$t3_raw" "not a directory"
  fi
  T3_CANON="$(canonical_dest "$t3_stripped")"
  if [ -z "$T3_CANON" ]; then
    refuse_t3_userdata "$t3_raw" "an unresolvable path"
  fi
  if [ "$T3_CANON" = "/" ]; then
    refuse_t3_userdata "$t3_raw" "the filesystem root"
  fi
  if [ "$T3_CANON" = "$SRC_PHYS" ] || [ "$T3_CANON" = "$SRC" ] ||
     [ "$t3_stripped" = "$SRC" ] || [ "$t3_stripped" = "$SRC_PHYS" ]; then
    refuse_t3_userdata "$t3_raw" "the source checkout"
  fi
  case "$T3_CANON" in
    "$SRC_PHYS"/*|"$SRC"/*) refuse_t3_userdata "$t3_raw" "inside the source checkout" ;;
  esac
  if { [ -n "$HOME_PHYS" ] && [ "$T3_CANON" = "$HOME_PHYS" ]; } ||
     { [ -n "${HOME:-}" ] && { [ "$t3_raw" = "$HOME" ] || [ "$t3_stripped" = "$HOME" ]; }; }; then
    refuse_t3_userdata "$t3_raw" "the HOME directory"
  fi
}

agy_has_artifacts() {
  local dir="$1"
  if [ -z "$dir" ] || [ ! -d "$dir" ]; then
    return 1
  fi
  if [ -f "$dir/.harness-manifest" ] ||
     [ -f "$dir/HARNESS.md" ] ||
     [ -f "$dir/PROVIDERS.md" ] ||
     [ -f "$dir/rules/HARNESS.md" ] ||
     [ -f "$dir/rules/PROVIDERS.md" ] ||
     [ -f "$dir/skills/oneshot/SKILL.md" ] ||
     [ -d "$dir/skills/_harness" ] ||
     [ -f "$dir/agents/implementer.md" ] ||
     [ -f "$dir/plugins/oneshot-harness/.harness-manifest" ]; then
    return 0
  fi
  return 1
}

agy_seen_canons=()
agy_canon_seen() {
  local want="$1" c
  if [ "${#agy_seen_canons[@]}" -gt 0 ]; then
    for c in "${agy_seen_canons[@]}"; do
      [ "$c" = "$want" ] && return 0
    done
  fi
  return 1
}

job_targets=()
job_override_agy=()
job_agy_configs=()
for tok in "${selected_targets[@]}"; do
  if [ "$tok" != "antigravity" ] || [ "$agy_single_root" -eq 1 ]; then
    job_targets+=("$tok")
    job_override_agy+=(0)
    job_agy_configs+=("")
    continue
  fi

  agy_jobs_before="${#job_targets[@]}"
  agy_primary_raw="${ANTIGRAVITY_CONFIG-${HOME:-}/.gemini/config}"
  agy_probe_dir="$agy_primary_raw"
  while [ "${agy_probe_dir%/}" != "$agy_probe_dir" ]; do
    agy_probe_dir="${agy_probe_dir%/}"
  done

  # Install mode always claims the standalone root. Verify only claims it when
  # harness artifacts already live there, so a machine with nothing but T3 Code
  # instances does not fail on an empty standalone destination.
  agy_standalone_added=0
  if [ "$verify_mode" -eq 0 ] || agy_has_artifacts "$agy_probe_dir"; then
    job_targets+=("antigravity")
    job_override_agy+=(0)
    job_agy_configs+=("")
    agy_standalone_added=1
  fi

  agy_seen_canons=()
  agy_primary_compact="${agy_primary_raw//[[:space:]]/}"
  agy_primary_compact="${agy_primary_compact//\//}"
  if [ -n "$agy_primary_compact" ]; then
    agy_primary_stripped="$agy_primary_raw"
    while [ "${agy_primary_stripped%/}" != "$agy_primary_stripped" ]; do
      agy_primary_stripped="${agy_primary_stripped%/}"
    done
    case "$agy_primary_stripped" in
      ''|.|..|../*|*/..|*/../*) ;;
      *)
        if { [ ! -L "$agy_primary_stripped" ] || [ -e "$agy_primary_stripped" ]; } &&
           { [ ! -e "$agy_primary_stripped" ] || [ -d "$agy_primary_stripped" ]; }; then
          agy_primary_canon="$(canonical_dest "$agy_primary_stripped")"
          if [ -n "$agy_primary_canon" ]; then
            agy_seen_canons+=("$agy_primary_canon")
          fi
        fi
        ;;
    esac
  fi

  if [ -z "${ANTIGRAVITY_CONFIG+x}" ] || [ -n "${T3_USERDATA_DIR+x}" ]; then
    T3_CANON=""
    if [ -n "${T3_USERDATA_DIR+x}" ]; then
      validate_t3_userdata_dir "$T3_USERDATA_DIR"
    else
      T3_RAW="${HOME:-}/.t3/userdata"
      if [ -n "${HOME:-}" ] && [ -d "$T3_RAW" ]; then
        validate_t3_userdata_dir "$T3_RAW"
      fi
    fi
    if [ -n "$T3_CANON" ]; then
      for p in "$T3_CANON/providers" "$T3_CANON/providers/antigravity"; do
        if [ -L "$p" ] || { [ -e "$p" ] && [ ! -d "$p" ]; }; then
          printf 'install.sh: refusing unsafe T3 provider path: %s\n' "$p" >&2
          exit 1
        fi
      done
      if [ -d "$T3_CANON/providers/antigravity" ]; then
        had_lc_all=0
        saved_lc_all=""
        if [ -n "${LC_ALL+x}" ]; then
          had_lc_all=1
          saved_lc_all="$LC_ALL"
        fi
        LC_ALL=C
        shopt -s nullglob
        t3_entries=("$T3_CANON/providers/antigravity"/[!.]*)
        shopt -u nullglob
        if [ "$had_lc_all" -eq 1 ]; then
          LC_ALL="$saved_lc_all"
        else
          unset LC_ALL
        fi
        if [ "${#t3_entries[@]}" -gt 0 ]; then
          for inst in "${t3_entries[@]}"; do
            if [ -L "$inst" ]; then
              printf 'install.sh: refusing symlinked T3 provider instance: %s\n' "$inst" >&2
              exit 1
            fi
            [ -d "$inst" ] || continue
            inst_cfg="$inst/config"
            if [ -L "$inst_cfg" ] || { [ -e "$inst_cfg" ] && [ ! -d "$inst_cfg" ]; }; then
              printf 'install.sh: refusing symlinked T3 provider instance: %s\n' "$inst_cfg" >&2
              exit 1
            fi
            inst_canon="$(canonical_dest "$inst_cfg")"
            if ! agy_canon_seen "$inst_canon"; then
              agy_seen_canons+=("$inst_canon")
              job_targets+=("antigravity")
              job_override_agy+=(1)
              job_agy_configs+=("$inst_cfg")
            fi
          done
        fi
      fi
    fi
  fi

  # No root at all was claimed: fall back to the standalone destination so the
  # job list is never empty (verify then reports the missing install itself).
  if [ "$agy_standalone_added" -eq 0 ] && [ "${#job_targets[@]}" -eq "$agy_jobs_before" ]; then
    job_targets+=("antigravity")
    job_override_agy+=(0)
    job_agy_configs+=("")
  fi
done

read_prev_binding() {
  local dest_canon="$1" target_host="$2"
  local manifest_path="$dest_canon/.harness-manifest"
  local legacy_dir="$dest_canon/plugins/oneshot-harness"
  local legacy_manifest="$legacy_dir/.harness-manifest"
  local mline entry
  PREV_MANIFEST_SOURCE=""
  prev_bad_manifest=0
  prev_profile=""
  prev_profile_present=0
  prev_profile_file=""
  prev_profile_file_present=0
  prev_providers=""
  prev_providers_present=0
  prev_entry_present=0
  prev_profile_legacy=0
  prev_pm=""
  prev_pm_present=0
  if [ -L "$manifest_path" ] || { [ -e "$manifest_path" ] && [ ! -f "$manifest_path" ]; }; then
    prev_bad_manifest=1
    return 0
  fi
  if [ -f "$manifest_path" ]; then
    PREV_MANIFEST_SOURCE="$manifest_path"
  elif [ "$target_host" = "antigravity" ] &&
       [ ! -L "$dest_canon/plugins" ] && [ -d "$dest_canon/plugins" ] &&
       [ ! -L "$legacy_dir" ] && [ -d "$legacy_dir" ] &&
       [ ! -L "$legacy_manifest" ] && [ -f "$legacy_manifest" ]; then
    PREV_MANIFEST_SOURCE="$legacy_manifest"
  fi
  if [ -n "$PREV_MANIFEST_SOURCE" ]; then
    while IFS= read -r mline || [ -n "$mline" ]; do
      case "$mline" in
        '# profile '*) prev_profile="${mline#'# profile '}"; prev_profile_present=1; break ;;
        '# profile-file '*) prev_profile_file="${mline#'# profile-file '}"; prev_profile_file_present=1; break ;;
        '# providers '*) prev_providers="${mline#'# providers '}"; prev_providers_present=1; break ;;
        *)
          entry="${mline#"${mline%%[![:space:]]*}"}"
          case "$entry" in ''|\#*) ;; *) prev_entry_present=1 ;; esac
          ;;
      esac
    done <"$PREV_MANIFEST_SOURCE"
    while IFS= read -r mline || [ -n "$mline" ]; do
      case "$mline" in
        '# pm '*) prev_pm="${mline#'# pm '}"; prev_pm_present=1; break ;;
      esac
    done <"$PREV_MANIFEST_SOURCE"
  fi
  if [ "$prev_profile_present" -eq 0 ] && [ "$prev_profile_file_present" -eq 0 ] && [ "$prev_providers_present" -eq 0 ] &&
     { [ "$prev_entry_present" -eq 1 ] || { [ -z "$PREV_MANIFEST_SOURCE" ] && [ -f "$dest_canon/HARNESS.md" ]; }; }; then
    prev_profile=opencode-go
    prev_profile_present=1
    prev_profile_legacy=1
  fi
  return 0
}

# When multiple jobs are scheduled (multiple targets or standalone + T3 instances),
# run each job in its own clean invocation so per-root destination validation,
# manifest tracking, and temp cleanup stay isolated. A nonce-guarded atomic
# preflight pass runs across all jobs first so any invalid destination or
# collision aborts before any root is mutated.
if [ "${#job_targets[@]}" -gt 1 ]; then
  if [ "$verify_mode" -eq 1 ]; then
    trap 'rm -f -- ${sr_token_file:+"$sr_token_file"}' EXIT
    sr_token_file="$(mktemp "${TMPDIR:-/tmp}/harness-sr.XXXXXXXX")"
    chmod 0600 "$sr_token_file"
    sr_token="$$-$(date +%s)-${RANDOM:-0}-sr"
    printf '%s' "$sr_token" >"$sr_token_file"
    verify_rc=0
    for idx in "${!job_targets[@]}"; do
      jt="${job_targets[$idx]}"
      if [ "${job_override_agy[$idx]}" -eq 1 ]; then
        ANTIGRAVITY_CONFIG="${job_agy_configs[$idx]}" \
          HARNESS_AGY_SINGLE_ROOT_FILE="$sr_token_file" HARNESS_AGY_SINGLE_ROOT="$sr_token" \
          "$SRC/install.sh" --verify --target "$jt" || verify_rc=1
      else
        HARNESS_AGY_SINGLE_ROOT_FILE="$sr_token_file" HARNESS_AGY_SINGLE_ROOT="$sr_token" \
          "$SRC/install.sh" --verify --target "$jt" || verify_rc=1
      fi
    done
    rm -f -- "$sr_token_file"
    sr_token_file=""
    exit "$verify_rc"
  fi
  sub_args=()
  [ "$force" -eq 1 ] && sub_args+=("--force")
  [ "$prune" -eq 1 ] && sub_args+=("--prune")
  # Children never prompt (stdin is /dev/null); the parent asks once on a TTY
  # when some root has no recorded backlog tracker and hands the answer down
  # as an internal default (HARNESS_PM_DEFAULT), which a child applies only
  # when its own root records no tracker. Only an explicit --pm overrides
  # every root.
  if [ "$pm_given" -eq 0 ] && [ "$preflight_only" -eq 0 ] && [ -t 0 ]; then
    pm_unrecorded=0
    for idx in "${!job_targets[@]}"; do
      if [ "${job_override_agy[$idx]}" -eq 1 ]; then
        pm_root="${job_agy_configs[$idx]}"
      else
        case "${job_targets[$idx]}" in
          opencode)    pm_root="${OPENCODE_CONFIG-${HOME:-}/.config/opencode}" ;;
          codex)       pm_root="${CODEX_HOME-${HOME:-}/.codex}" ;;
          antigravity) pm_root="${ANTIGRAVITY_CONFIG-${HOME:-}/.gemini/config}" ;;
          claude)      pm_root="${CLAUDE_CONFIG_DIR-${HOME:-}/.claude}" ;;
        esac
      fi
      if [ -z "$pm_root" ] || [ -L "$pm_root/.harness-manifest" ] || [ ! -f "$pm_root/.harness-manifest" ] ||
         ! grep -q '^# pm ' "$pm_root/.harness-manifest" 2>/dev/null; then
        pm_unrecorded=1
        break
      fi
    done
    if [ "$pm_unrecorded" -eq 1 ]; then
      prompt_pm
      HARNESS_PM_DEFAULT="$pm_arg"
      export HARNESS_PM_DEFAULT
    fi
  fi
  [ "$pm_given" -eq 1 ] && sub_args+=("--pm" "$pm_arg")
  if [ "$profile_given" -eq 1 ]; then
    sub_args+=("--profile" "$profile")
  elif [ "$profile_file_given" -eq 1 ]; then
    sub_args+=("--profile-file" "$profile_file_arg")
  elif [ "$providers_given" -eq 1 ]; then
    sub_args+=("--providers" "$providers_arg")
  fi
  agy_standalone_args=()
  agy_t3_args=()
  if [ "${#sub_args[@]}" -gt 0 ]; then
    agy_standalone_args=("${sub_args[@]}")
    agy_t3_args=("${sub_args[@]}")
  fi
  has_agy_override=0
  for idx in "${!job_override_agy[@]}"; do
    if [ "${job_override_agy[$idx]}" -eq 1 ]; then
      has_agy_override=1
      break
    fi
  done
  if [ "$has_agy_override" -eq 1 ] && [ "$profile_given" -eq 0 ] && [ "$profile_file_given" -eq 0 ] && [ "$providers_given" -eq 0 ]; then
    agy_standalone_bad=0
    agy_standalone_bound=0
    agy_primary_raw="${ANTIGRAVITY_CONFIG-${HOME:-}/.gemini/config}"
    agy_primary_compact="${agy_primary_raw//[[:space:]]/}"
    agy_primary_compact="${agy_primary_compact//\//}"
    if [ -z "$agy_primary_compact" ]; then
      agy_standalone_bad=1
    else
      agy_primary_stripped="$agy_primary_raw"
      while [ "${agy_primary_stripped%/}" != "$agy_primary_stripped" ]; do
        agy_primary_stripped="${agy_primary_stripped%/}"
      done
      [ -n "$agy_primary_stripped" ] || agy_primary_stripped="/"
      case "$agy_primary_stripped" in
        ''|.|..|../*|*/..|*/../*) agy_standalone_bad=1 ;;
        *)
          if [ -L "$agy_primary_stripped" ] && [ ! -e "$agy_primary_stripped" ]; then
            agy_standalone_bad=1
          elif [ -e "$agy_primary_stripped" ] && [ ! -d "$agy_primary_stripped" ]; then
            agy_standalone_bad=1
          else
            agy_primary_canon="$(canonical_dest "$agy_primary_stripped")"
            if [ -z "$agy_primary_canon" ] || [ "$agy_primary_canon" = "/" ] ||
               [ "$agy_primary_canon" = "$SRC_PHYS" ] || [ "$agy_primary_canon" = "$SRC" ] ||
               [ "$agy_primary_stripped" = "$SRC" ] || [ "$agy_primary_stripped" = "$SRC_PHYS" ]; then
              agy_standalone_bad=1
            else
              case "$agy_primary_canon" in
                "$SRC_PHYS"/*|"$SRC"/*) agy_standalone_bad=1 ;;
              esac
              if { [ -n "$HOME_PHYS" ] && [ "$agy_primary_canon" = "$HOME_PHYS" ]; } ||
                 { [ -n "${HOME:-}" ] && { [ "$agy_primary_raw" = "$HOME" ] || [ "$agy_primary_stripped" = "$HOME" ]; }; }; then
                agy_standalone_bad=1
              fi
            fi
            if [ "$agy_standalone_bad" -eq 0 ] && [ -d "$agy_primary_stripped" ]; then
              read_prev_binding "$agy_primary_canon" "antigravity"
              if [ "$prev_bad_manifest" -eq 1 ]; then
                agy_standalone_bad=1
              elif [ "$prev_profile_file_present" -eq 1 ] && [ -n "$prev_profile_file" ]; then
                agy_t3_args+=("--profile-file" "$prev_profile_file")
                agy_standalone_bound=1
              elif [ "$prev_providers_present" -eq 1 ] && [ -n "$prev_providers" ]; then
                agy_t3_args+=("--providers" "$prev_providers")
                agy_standalone_bound=1
              elif [ "$prev_profile_present" -eq 1 ] && [ -n "$prev_profile" ]; then
                agy_t3_args+=("--profile" "$prev_profile")
                agy_standalone_bound=1
              elif [ "$prev_profile_file_present" -eq 1 ] || [ "$prev_providers_present" -eq 1 ] || [ "$prev_profile_present" -eq 1 ]; then
                agy_standalone_bound=1
              fi
            fi
          fi
          ;;
      esac
    fi
    if [ "$agy_standalone_bad" -eq 0 ] && [ "$agy_standalone_bound" -eq 0 ]; then
      for idx in "${!job_override_agy[@]}"; do
        [ "${job_override_agy[$idx]}" -eq 1 ] || continue
        t3_cfg="${job_agy_configs[$idx]}"
        [ ! -L "$t3_cfg" ] && [ -d "$t3_cfg" ] || continue
        t3_canon="$(canonical_dest "$t3_cfg")"
        [ -n "$t3_canon" ] || continue
        read_prev_binding "$t3_canon" "antigravity"
        if [ "$prev_bad_manifest" -eq 1 ]; then
          break
        elif [ "$prev_profile_file_present" -eq 1 ] && [ -n "$prev_profile_file" ]; then
          agy_standalone_args+=("--profile-file" "$prev_profile_file")
          agy_t3_args+=("--profile-file" "$prev_profile_file")
          break
        elif [ "$prev_providers_present" -eq 1 ] && [ -n "$prev_providers" ]; then
          agy_standalone_args+=("--providers" "$prev_providers")
          agy_t3_args+=("--providers" "$prev_providers")
          break
        elif [ "$prev_profile_present" -eq 1 ] && [ -n "$prev_profile" ]; then
          agy_standalone_args+=("--profile" "$prev_profile")
          agy_t3_args+=("--profile" "$prev_profile")
          break
        elif [ "$prev_profile_file_present" -eq 1 ] || [ "$prev_providers_present" -eq 1 ] || [ "$prev_profile_present" -eq 1 ]; then
          break
        fi
      done
    fi
  fi
  invoke_subjob() {
    local idx="$1" is_pf="$2"
    local jt="${job_targets[$idx]}"
    local jargs=()
    if [ "${job_override_agy[$idx]}" -eq 1 ]; then
      [ "${#agy_t3_args[@]}" -gt 0 ] && jargs=("${agy_t3_args[@]}")
      if [ "$is_pf" -eq 1 ]; then
        if [ "${#jargs[@]}" -gt 0 ]; then
          ANTIGRAVITY_CONFIG="${job_agy_configs[$idx]}" \
            HARNESS_PREFLIGHT_TOKEN_FILE="$pf_token_file" HARNESS_PREFLIGHT_TOKEN="$pf_token" \
            HARNESS_AGY_SINGLE_ROOT_FILE="$sr_token_file" HARNESS_AGY_SINGLE_ROOT="$sr_token" \
            "$SRC/install.sh" "${jargs[@]}" --target "$jt" </dev/null
        else
          ANTIGRAVITY_CONFIG="${job_agy_configs[$idx]}" \
            HARNESS_PREFLIGHT_TOKEN_FILE="$pf_token_file" HARNESS_PREFLIGHT_TOKEN="$pf_token" \
            HARNESS_AGY_SINGLE_ROOT_FILE="$sr_token_file" HARNESS_AGY_SINGLE_ROOT="$sr_token" \
            "$SRC/install.sh" --target "$jt" </dev/null
        fi
      else
        if [ "${#jargs[@]}" -gt 0 ]; then
          ANTIGRAVITY_CONFIG="${job_agy_configs[$idx]}" \
            HARNESS_AGY_SINGLE_ROOT_FILE="$sr_token_file" HARNESS_AGY_SINGLE_ROOT="$sr_token" \
            "$SRC/install.sh" "${jargs[@]}" --target "$jt" </dev/null
        else
          ANTIGRAVITY_CONFIG="${job_agy_configs[$idx]}" \
            HARNESS_AGY_SINGLE_ROOT_FILE="$sr_token_file" HARNESS_AGY_SINGLE_ROOT="$sr_token" \
            "$SRC/install.sh" --target "$jt" </dev/null
        fi
      fi
    else
      if [ "$jt" = "antigravity" ]; then
        [ "${#agy_standalone_args[@]}" -gt 0 ] && jargs=("${agy_standalone_args[@]}")
      else
        [ "${#sub_args[@]}" -gt 0 ] && jargs=("${sub_args[@]}")
      fi
      if [ "$is_pf" -eq 1 ]; then
        if [ "${#jargs[@]}" -gt 0 ]; then
          HARNESS_PREFLIGHT_TOKEN_FILE="$pf_token_file" HARNESS_PREFLIGHT_TOKEN="$pf_token" \
            HARNESS_AGY_SINGLE_ROOT_FILE="$sr_token_file" HARNESS_AGY_SINGLE_ROOT="$sr_token" \
            "$SRC/install.sh" "${jargs[@]}" --target "$jt" </dev/null
        else
          HARNESS_PREFLIGHT_TOKEN_FILE="$pf_token_file" HARNESS_PREFLIGHT_TOKEN="$pf_token" \
            HARNESS_AGY_SINGLE_ROOT_FILE="$sr_token_file" HARNESS_AGY_SINGLE_ROOT="$sr_token" \
            "$SRC/install.sh" --target "$jt" </dev/null
        fi
      else
        if [ "${#jargs[@]}" -gt 0 ]; then
          HARNESS_AGY_SINGLE_ROOT_FILE="$sr_token_file" HARNESS_AGY_SINGLE_ROOT="$sr_token" \
            "$SRC/install.sh" "${jargs[@]}" --target "$jt" </dev/null
        else
          HARNESS_AGY_SINGLE_ROOT_FILE="$sr_token_file" HARNESS_AGY_SINGLE_ROOT="$sr_token" \
            "$SRC/install.sh" --target "$jt" </dev/null
        fi
      fi
    fi
  }
  trap 'rm -f -- ${pf_token_file:+"$pf_token_file"} ${sr_token_file:+"$sr_token_file"}' EXIT
  pf_token_file="$(mktemp "${TMPDIR:-/tmp}/harness-pf.XXXXXXXX")"
  chmod 0600 "$pf_token_file"
  pf_token="$$-$(date +%s)-${RANDOM:-0}"
  printf '%s' "$pf_token" >"$pf_token_file"
  sr_token_file="$(mktemp "${TMPDIR:-/tmp}/harness-sr.XXXXXXXX")"
  chmod 0600 "$sr_token_file"
  sr_token="$$-$(date +%s)-${RANDOM:-0}-sr"
  printf '%s' "$sr_token" >"$sr_token_file"
  for idx in "${!job_targets[@]}"; do
    invoke_subjob "$idx" 1
  done
  rm -f -- "$pf_token_file"
  pf_token_file=""
  if [ "$preflight_only" -eq 1 ]; then
    rm -f -- "$sr_token_file"
    sr_token_file=""
    exit 0
  fi
  for idx in "${!job_targets[@]}"; do
    invoke_subjob "$idx" 0
  done
  rm -f -- "$sr_token_file"
  sr_token_file=""
  if [ "$target_given" -eq 0 ] && { { [ -n "${T3_USERDATA_DIR:-}" ] && [ -d "$T3_USERDATA_DIR" ]; } || [ -d "${HOME:-}/.t3/userdata" ]; }; then
    printf "tip: T3 Code detected; pass '--target all' to install across all T3-connected providers (Antigravity, Codex, OpenCode, Claude).\n"
  fi
  exit 0
fi

TARGET_HOST="${job_targets[0]}"
if [ "${job_override_agy[0]}" -eq 1 ]; then
  ANTIGRAVITY_CONFIG="${job_agy_configs[0]}"
fi

# Destination validation. Runs before any path is created or removed, and
# before the trailing slash is stripped, so a hostile or degenerate
# config variable never reaches the install or prune loops: a value made only
# of whitespace and slashes names no directory at all, "/" and "//" are the
# filesystem root, "." under --force can unlink files out of the source tree,
# a destination inside the source checkout can overwrite it, and a whitespace
# value silently installs into a relative directory. Only an unset variable
# falls back to the default, so an explicitly empty value is caught instead of
# being replaced.
case "$TARGET_HOST" in
  opencode)    DEST_RAW="${OPENCODE_CONFIG-$HOME/.config/opencode}" ;;
  codex)       DEST_RAW="${CODEX_HOME-$HOME/.codex}" ;;
  antigravity) DEST_RAW="${ANTIGRAVITY_CONFIG-$HOME/.gemini/config}" ;;
  claude)      DEST_RAW="${CLAUDE_CONFIG_DIR-$HOME/.claude}" ;;
esac

# Degenerate values: strip whitespace and slashes; nothing left means there is
# no directory component to install into (empty, " ", "/", "//", "/ /").
DEST_COMPACT="${DEST_RAW//[[:space:]]/}"
DEST_COMPACT="${DEST_COMPACT//\//}"
if [ -z "$DEST_COMPACT" ]; then
  printf 'install.sh: refusing unsafe destination: %s\n' "$DEST_RAW" >&2
  exit 1
fi

# One refusal message per unsafe case; the reason is named on the same line.
refuse_dest() {
  printf 'install.sh: refusing unsafe destination: %s (%s)\n' "$DEST_RAW" "$1" >&2
  exit 1
}

DEST_STRIPPED="$DEST_RAW"
while [ "${DEST_STRIPPED%/}" != "$DEST_STRIPPED" ]; do
  DEST_STRIPPED="${DEST_STRIPPED%/}"
done
[ -n "$DEST_STRIPPED" ] || DEST_STRIPPED="/"

# A bare self reference or any parent-traversal component is refused before
# resolution, so relative paths such as nonexistent/../evil cannot slip past
# canonical_dest when the leading component does not exist yet.
case "$DEST_STRIPPED" in
  .|..|../*|*/..|*/../*) refuse_dest "a relative self or parent reference" ;;
esac

# A dangling destination symlink cannot hold anything: mkdir -p follows it and
# creates the link target, so refuse before any directory is made.
if [ -L "$DEST_STRIPPED" ] && [ ! -e "$DEST_STRIPPED" ]; then
  printf 'install.sh: destination symlink is dangling: %s\n' "$DEST_RAW" >&2
  exit 1
fi

if [ -e "$DEST_STRIPPED" ] && [ ! -d "$DEST_STRIPPED" ]; then
  printf 'install.sh: destination is not a directory: %s\n' "$DEST_RAW" >&2
  exit 1
fi

DEST_CANON="$(canonical_dest "$DEST_STRIPPED")"
if [ -z "$DEST_CANON" ]; then
  refuse_dest "an unresolvable path"
fi

# The filesystem root, reached directly ("/", already refused above) or
# through an alias such as "/." or "/./".
if [ "$DEST_CANON" = "/" ]; then
  refuse_dest "the filesystem root"
fi

# The source checkout itself, or anything nested inside it: --force would
# rewrite the harness sources in place.
if [ "$DEST_CANON" = "$SRC_PHYS" ] || [ "$DEST_CANON" = "$SRC" ] ||
   [ "$DEST_STRIPPED" = "$SRC" ] || [ "$DEST_STRIPPED" = "$SRC_PHYS" ]; then
  refuse_dest "the source checkout"
fi
case "$DEST_CANON" in
  "$SRC_PHYS"/*|"$SRC"/*) refuse_dest "inside the source checkout" ;;
esac

# HOME itself would scatter HARNESS.md and agents over the home directory.
if [ "$DEST_CANON" = "$HOME_PHYS" ] ||
   { [ -n "${HOME:-}" ] && { [ "$DEST_RAW" = "$HOME" ] || [ "$DEST_STRIPPED" = "$HOME" ]; }; }; then
  refuse_dest "the HOME directory"
fi

DEST="$DEST_CANON"

SHARED_OC_CANON=""
SHARED_STATE=""
if [ "$TARGET_HOST" != "opencode" ]; then
  SHARED_OC_RAW="${OPENCODE_CONFIG-$HOME/.config/opencode}"
  SHARED_OC_COMPACT="${SHARED_OC_RAW//[[:space:]]/}"
  SHARED_OC_COMPACT="${SHARED_OC_COMPACT//\//}"
  if [ -z "$SHARED_OC_COMPACT" ]; then
    printf 'install.sh: refusing unsafe shared state root: %s\n' "$SHARED_OC_RAW" >&2
    exit 1
  fi
  refuse_shared_oc() {
    printf 'install.sh: refusing unsafe shared state root: %s (%s)\n' "$SHARED_OC_RAW" "$1" >&2
    exit 1
  }
  SHARED_OC_STRIPPED="$SHARED_OC_RAW"
  while [ "${SHARED_OC_STRIPPED%/}" != "$SHARED_OC_STRIPPED" ]; do
    SHARED_OC_STRIPPED="${SHARED_OC_STRIPPED%/}"
  done
  [ -n "$SHARED_OC_STRIPPED" ] || SHARED_OC_STRIPPED="/"
  case "$SHARED_OC_STRIPPED" in
    .|..|../*|*/..|*/../*) refuse_shared_oc "a relative self or parent reference" ;;
  esac
  if [ -L "$SHARED_OC_STRIPPED" ] && [ ! -e "$SHARED_OC_STRIPPED" ]; then
    printf 'install.sh: shared state root symlink is dangling: %s\n' "$SHARED_OC_RAW" >&2
    exit 1
  fi
  if [ -e "$SHARED_OC_STRIPPED" ] && [ ! -d "$SHARED_OC_STRIPPED" ]; then
    printf 'install.sh: shared state root is not a directory: %s\n' "$SHARED_OC_RAW" >&2
    exit 1
  fi
  SHARED_OC_CANON="$(canonical_dest "$SHARED_OC_STRIPPED")"
  if [ -z "$SHARED_OC_CANON" ]; then
    refuse_shared_oc "an unresolvable path"
  fi
  if [ "$SHARED_OC_CANON" = "/" ]; then
    refuse_shared_oc "the filesystem root"
  fi
  if [ "$SHARED_OC_CANON" = "$SRC_PHYS" ] || [ "$SHARED_OC_CANON" = "$SRC" ] ||
     [ "$SHARED_OC_STRIPPED" = "$SRC" ] || [ "$SHARED_OC_STRIPPED" = "$SRC_PHYS" ]; then
    refuse_shared_oc "the source checkout"
  fi
  case "$SHARED_OC_CANON" in
    "$SRC_PHYS"/*|"$SRC"/*) refuse_shared_oc "inside the source checkout" ;;
  esac
  if [ "$SHARED_OC_CANON" = "$HOME_PHYS" ] ||
     { [ -n "${HOME:-}" ] && { [ "$SHARED_OC_RAW" = "$HOME" ] || [ "$SHARED_OC_STRIPPED" = "$HOME" ]; }; }; then
    refuse_shared_oc "the HOME directory"
  fi
  SHARED_STATE="$SHARED_OC_CANON/state"
fi

MANIFEST="$DEST/.harness-manifest"
if [ -L "$MANIFEST" ] || { [ -e "$MANIFEST" ] && [ ! -f "$MANIFEST" ]; }; then
  printf 'install.sh: manifest path is not a regular file: %s\n' "$MANIFEST" >&2
  exit 1
fi

# opencode_instructions MODE FILE: wire HARNESS.md and PROVIDERS.md into
# user-owned OpenCode config (opencode.json or opencode.jsonc) without touching
# unrelated keys, comments, or trailing commas. Never rewrites symlinks,
# non-regular files, malformed configs, or non-array instructions values.
# Exit codes: 0 wired/updated/created, 1 absent (check), 2 write/create failed,
# 3 interpreter unavailable, 4 unreadable or invalid JSON/JSONC object,
# 5 non-regular or broken/cyclic symlink, 6 missing entries or non-array
# instructions, 7 symlinked config missing entries (apply, left unchanged).
opencode_instructions() {
  local python_bin="${HARNESS_PYTHON:-python3}"
  command -v -- "$python_bin" >/dev/null 2>&1 || return 3
  "$python_bin" - "$1" "$2" "$DEST" "$DEST_STRIPPED" "${HOME:-}" "${HOME_PHYS:-}" <<'PY'
import json, os, re, stat, sys, tempfile

mode, path, target_dest, target_raw, home_raw, home_canon = sys.argv[1:7]
home_raw = home_raw.rstrip("/")
home_canon = home_canon.rstrip("/")
want_files = ("HARNESS.md", "PROVIDERS.md")
want_entries = [f"{target_dest}/{name}" for name in want_files]
NUM_RE = re.compile(r"-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?")


def match_inst(value, name):
    # Older installs accepted bare names during verification. During install
    # only a global path works independently of the user's project.
    if mode == "check":
        legacy = value
        while legacy.startswith("./"):
            legacy = legacy[2:]
        if legacy == name:
            return True
    targets = {os.path.join(root, name) for root in (target_dest, target_raw)
               if os.path.isabs(root)}
    if value.startswith("~/"):
        return any(os.path.join(home, value[2:]) in targets
                   for home in (home_raw, home_canon) if home)
    return value in targets


class Parser:
    def __init__(self, text):
        self.text = text
        self.n = len(text)
        self.pos = 0

    def skip_trivia(self):
        t, n = self.text, self.n
        while self.pos < n:
            ch = t[self.pos]
            if ch in " \t\n\r":
                self.pos += 1
            elif t.startswith("//", self.pos):
                end = t.find("\n", self.pos + 2)
                self.pos = n if end == -1 else end
            elif t.startswith("/*", self.pos):
                end = t.find("*/", self.pos + 2)
                if end == -1:
                    raise ValueError("unterminated block comment")
                self.pos = end + 2
            else:
                break

    def parse_string(self):
        t, n = self.text, self.n
        start = self.pos
        if start >= n or t[start] != '"':
            raise ValueError("expected string")
        self.pos += 1
        while self.pos < n:
            ch = t[self.pos]
            if ch == "\\":
                self.pos += 2
                continue
            if ch == '"':
                self.pos += 1
                val = json.loads(t[start:self.pos])
                return val, start, self.pos
            if ord(ch) < 0x20:
                raise ValueError("unescaped control character")
            self.pos += 1
        raise ValueError("unterminated string")

    def parse_value(self, capture_array=False):
        self.skip_trivia()
        if self.pos >= self.n:
            raise ValueError("unexpected EOF")
        start = self.pos
        ch = self.text[self.pos]
        if ch == "{":
            obj = self.parse_object(is_top=False)
            return "object", obj, start, self.pos
        if ch == "[":
            arr = self.parse_array(capture_elements=capture_array)
            return "array", arr, start, self.pos
        if ch == '"':
            val, s, e = self.parse_string()
            return "string", val, s, e
        for lit in ("true", "false", "null"):
            if self.text.startswith(lit, self.pos):
                self.pos += len(lit)
                return "literal", lit, start, self.pos
        m = NUM_RE.match(self.text, self.pos)
        if m:
            self.pos = m.end()
            return "number", m.group(0), start, self.pos
        raise ValueError("invalid JSON value")

    def parse_array(self, capture_elements=False):
        open_pos = self.pos
        self.pos += 1
        self.skip_trivia()
        elements = []
        if self.pos < self.n and self.text[self.pos] == "]":
            close_pos = self.pos
            self.pos += 1
            return {"open": open_pos, "close": close_pos, "elements": elements, "trailing_comma": False}
        while self.pos < self.n:
            self.skip_trivia()
            kind, val, s, e = self.parse_value()
            if capture_elements:
                elements.append((kind, val, s, e))
            self.skip_trivia()
            if self.pos >= self.n:
                raise ValueError("unterminated array")
            ch = self.text[self.pos]
            if ch == ",":
                self.pos += 1
                self.skip_trivia()
                if self.pos < self.n and self.text[self.pos] == "]":
                    close_pos = self.pos
                    self.pos += 1
                    return {"open": open_pos, "close": close_pos, "elements": elements, "trailing_comma": True}
            elif ch == "]":
                close_pos = self.pos
                self.pos += 1
                return {"open": open_pos, "close": close_pos, "elements": elements, "trailing_comma": False}
            else:
                raise ValueError("expected , or ]")
        raise ValueError("unterminated array")

    def parse_object(self, is_top=False):
        open_pos = self.pos
        self.pos += 1
        self.skip_trivia()
        members = []
        if self.pos < self.n and self.text[self.pos] == "}":
            close_pos = self.pos
            self.pos += 1
            return {"open": open_pos, "close": close_pos, "members": members, "trailing_comma": False}
        while self.pos < self.n:
            self.skip_trivia()
            if self.pos >= self.n or self.text[self.pos] != '"':
                raise ValueError("expected object key")
            key, ks, _ = self.parse_string()
            self.skip_trivia()
            if self.pos >= self.n or self.text[self.pos] != ":":
                raise ValueError("expected :")
            self.pos += 1
            self.skip_trivia()
            vkind, vval, vs, ve = self.parse_value(capture_array=(is_top and key == "instructions"))
            if is_top:
                members.append({"key": key, "kstart": ks, "vkind": vkind, "vval": vval, "vstart": vs, "vend": ve})
            self.skip_trivia()
            if self.pos >= self.n:
                raise ValueError("unterminated object")
            ch = self.text[self.pos]
            if ch == ",":
                self.pos += 1
                self.skip_trivia()
                if self.pos < self.n and self.text[self.pos] == "}":
                    close_pos = self.pos
                    self.pos += 1
                    return {"open": open_pos, "close": close_pos, "members": members, "trailing_comma": True}
            elif ch == "}":
                close_pos = self.pos
                self.pos += 1
                return {"open": open_pos, "close": close_pos, "members": members, "trailing_comma": False}
            else:
                raise ValueError("expected , or }")
        raise ValueError("unterminated object")


def parse_root(text):
    p = Parser(text)
    p.skip_trivia()
    if p.pos >= p.n or text[p.pos] != "{":
        raise ValueError("root must be a JSON object")
    root = p.parse_object(is_top=True)
    p.skip_trivia()
    if p.pos != p.n:
        raise ValueError("trailing content after root object")
    return root


def inspect_root(root):
    inst_members = [m for m in root["members"] if m["key"] == "instructions"]
    if not inst_members:
        return "absent", None, list(want_entries)
    eff = inst_members[-1]
    if eff["vkind"] != "array":
        return "non_array", None, []
    arr = eff["vval"]
    if any(kind != "string" for kind, _, _, _ in arr["elements"]):
        return "non_array", None, []
    vals = [val for _, val, _, _ in arr["elements"]]
    missing = [
        entry
        for name, entry in zip(want_files, want_entries)
        if not any(match_inst(v, name) for v in vals)
    ]
    return ("ok" if not missing else "missing"), arr, missing


def append_items(text, container, values):
    # Splice just before the closing delimiter. Keep existing comments and
    # whitespace intact, including any comment following the last value.
    members = container.get("members")
    elements = container.get("elements")
    closing = container["close"]
    trailing = container["trailing_comma"]
    if (members or elements) and not trailing:
        end = members[-1]["vend"] if members else elements[-1][3]
        text = text[:end] + "," + text[end:]
        closing += 1
    addition = ", ".join(values) + ("," if trailing else "")
    opening = container["open"]
    if "\n" in text[opening:closing]:
        start = text.rfind("\n", opening, closing) + 1
        indent = text[start:closing]
        if not indent.strip():
            newline = "\r\n" if text[start-2:start] == "\r\n" else "\n"
            return text[:start] + indent + "  " + addition + newline + text[start:]
    gap = " " if closing > opening + 1 and not text[closing-1].isspace() else ""
    return text[:closing] + gap + addition + text[closing:]


def write_atomic(dest_path, content, file_mode, expect_stat=None):
    parent = os.path.dirname(dest_path)
    tmp_path = None
    try:
        fd, tmp_path = tempfile.mkstemp(prefix=".opencode-config.", suffix=".tmp", dir=parent)
        fd_owned = True
        try:
            os.fchmod(fd, file_mode)
            fh = os.fdopen(fd, "w", encoding="utf-8", newline="")
            fd_owned = False
            with fh:
                fh.write(content)
                fh.flush()
                os.fsync(fh.fileno())
        finally:
            if fd_owned:
                os.close(fd)
        if expect_stat is None:
            try:
                os.link(tmp_path, dest_path)
            except FileExistsError:
                os.unlink(tmp_path)
                tmp_path = None
                return "exists"
            except OSError:
                os.unlink(tmp_path)
                tmp_path = None
                fd2 = os.open(dest_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, file_mode)
                fd2_owned = True
                try:
                    fh2 = os.fdopen(fd2, "w", encoding="utf-8", newline="")
                    fd2_owned = False
                    with fh2:
                        fh2.write(content)
                        fh2.flush()
                        os.fsync(fh2.fileno())
                finally:
                    if fd2_owned:
                        os.close(fd2)
                return "created"
            os.unlink(tmp_path)
            tmp_path = None
            return "created"
        cur = os.lstat(dest_path)
        fields = ("st_dev", "st_ino", "st_size", "st_mtime_ns", "st_ctime_ns")
        if not stat.S_ISREG(cur.st_mode) or any(getattr(cur, f) != getattr(expect_stat, f) for f in fields):
            os.unlink(tmp_path)
            tmp_path = None
            return "changed"
        os.replace(tmp_path, dest_path)
        tmp_path = None
        return "updated"
    finally:
        if tmp_path is not None:
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


if not os.path.lexists(path):
    if mode == "check":
        sys.exit(1)
    fresh = (
        "{\n"
        '  "instructions": [\n'
        f"    {json.dumps(want_entries[0])},\n"
        f"    {json.dumps(want_entries[1])}\n"
        "  ]\n"
        "}\n"
    )
    try:
        res = write_atomic(path, fresh, 0o600, expect_stat=None)
    except FileExistsError:
        res = "exists"
    except OSError:
        sys.exit(2)
    if res == "created":
        print(f"opencode config: created {path} with HARNESS.md and PROVIDERS.md")
        sys.exit(0)

try:
    lst = os.lstat(path)
except OSError:
    sys.exit(5)

is_symlink = stat.S_ISLNK(lst.st_mode)
if is_symlink:
    try:
        st = os.stat(path)
    except OSError:
        sys.exit(5)
    if not stat.S_ISREG(st.st_mode):
        sys.exit(5)
elif not stat.S_ISREG(lst.st_mode):
    sys.exit(5)

try:
    open_flags = os.O_RDONLY | getattr(os, "O_NONBLOCK", 0)
    if not is_symlink:
        open_flags |= getattr(os, "O_NOFOLLOW", 0)
    rfd = os.open(path, open_flags)
    rfd_owned = True
    try:
        rst = os.fstat(rfd)
        if not stat.S_ISREG(rst.st_mode):
            sys.exit(5)
        if not is_symlink and (rst.st_ino, rst.st_dev) != (lst.st_ino, lst.st_dev):
            sys.exit(5)
        fh = os.fdopen(rfd, "r", encoding="utf-8", newline="")
        rfd_owned = False
        with fh:
            text = fh.read()
    finally:
        if rfd_owned:
            os.close(rfd)
    root = parse_root(text)
except (OSError, ValueError, RecursionError):
    sys.exit(4)

status, arr, missing = inspect_root(root)
if status == "ok":
    sys.exit(0)
if mode == "check":
    sys.exit(6)
if is_symlink:
    sys.exit(7)
if status == "non_array":
    sys.exit(6)

if not os.access(path, os.W_OK):
    sys.exit(2)

if status == "absent":
    new_text = append_items(text, root, ['"instructions": ' + json.dumps(missing)])
else:
    new_text = append_items(text, arr, [json.dumps(entry) for entry in missing])
try:
    check_status, _, _ = inspect_root(parse_root(new_text))
except (ValueError, RecursionError):
    sys.exit(2)
if check_status != "ok":
    sys.exit(2)

try:
    res = write_atomic(path, new_text, stat.S_IMODE(lst.st_mode), expect_stat=lst)
except OSError:
    sys.exit(2)
if res != "updated":
    sys.exit(2)
print(f"opencode config: updated {path} with HARNESS.md and PROVIDERS.md")
sys.exit(0)
PY
}

# Claude Code cost settings suggested by the harness: T3 Code starts every
# claudeAgent child as a top-level session, which on a subscription defaults
# to 1-hour prompt-cache writes (2x input price) although child turns are
# seconds apart. Create settings.json only if absent; never edit an existing file.
CLAUDE_COST_SETTINGS='promptCacheTtl="5m"'
# HARNESS_PYTHON overrides python3 (e.g. use a real interpreter instead of a shim).

# claude_cost_settings MODE FILE: apply creates an absent file exclusively;
# both modes inspect an existing path read-only. Exit codes: 0 correct/created,
# 1 absent (check), 2 creation failed, 3 interpreter unavailable, 4 unreadable
# or invalid JSON object, 5 non-regular or inaccessible path (including
# broken/cyclic symlinks), 6 existing object lacks the wanted settings.
claude_cost_settings() {
  local python_bin="${HARNESS_PYTHON:-python3}"
  command -v -- "$python_bin" >/dev/null 2>&1 || return 3
  "$python_bin" - "$1" "$2" <<'PY'
import json, os, stat, sys
mode, path = sys.argv[1], sys.argv[2]
want = {"promptCacheTtl": "5m"}

if not os.path.lexists(path):
    if mode == "check":
        sys.exit(1)
    try:
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    except FileExistsError:
        pass  # Another process created the path; inspect it read-only.
    except OSError:
        sys.exit(2)
    else:
        try:
            with os.fdopen(fd, "w") as fh:
                json.dump(want, fh)
                fh.write("\n")
        except OSError:
            sys.exit(2)
        print(f'claude settings: created {path} with promptCacheTtl "5m"')
        sys.exit(0)

def reject_constant(value):
    raise ValueError(f"Invalid JSON constant: {value}")

try:
    target_stat = os.stat(path)
except OSError:
    sys.exit(5)
if not stat.S_ISREG(target_stat.st_mode):
    sys.exit(5)
try:
    with open(path) as fh:
        data = json.load(fh, parse_constant=reject_constant)
except (OSError, ValueError):
    sys.exit(4)
if not isinstance(data, dict):
    sys.exit(4)
sys.exit(0 if all(data.get(k) == v for k, v in want.items()) else 6)
PY
}

verify_combined_instructions() {
  local doc="$1"
  grep -qF '# Cybernetic SDLC Harness' "$doc" &&
    grep -qF '## Dispatch Adapter' "$doc" &&
    grep -qE '^\|[[:space:]]*implementer[[:space:]]*\|[[:space:]]*primary[[:space:]]*\|' "$doc"
}

verify_agy_rule() {
  local rule_file="$1"
  awk '
    NR == 1 {
      if ($0 != "---") exit 1
      in_fm = 1
      next
    }
    in_fm && $0 == "---" {
      in_fm = 0
      closed = 1
      exit (has_trigger ? 0 : 1)
    }
    in_fm && /^[[:space:]]*trigger:[[:space:]]*always_on[[:space:]]*$/ {
      has_trigger = 1
    }
    END {
      if (!closed || !has_trigger) exit 1
    }
  ' "$rule_file"
}

REQUIRED_ROLES='scout implementer implementer-deep patch tester reviewer-a reviewer-b reviewer-c task-reviewer'

validate_profile() {
  PROFILE_NAME="$2" REQUIRED_ROLES="$REQUIRED_ROLES" awk -F '|' '
    BEGIN {
      profile = ENVIRON["PROFILE_NAME"]
      n = split(ENVIRON["REQUIRED_ROLES"], ordered, " ")
      for (i = 1; i <= n; i++) {
        known[ordered[i]] = 1
        dispatched[ordered[i]] = 1
      }
      known["designer"] = known["planner"] = 1
      dispatched["designer"] = dispatched["planner"] = 1
      known["driver"] = known["compaction"] = 1
      section = "roles"
    }
    function invalid(reason) {
      printf "install.sh: profile %s invalid row: %s %s: %s\n", profile, $2, $3, reason > "/dev/stderr"
      failed = 1
      exit 1
    }
    function invalid_pool(reason) {
      printf "install.sh: profile %s invalid pool row: %s: %s\n", profile, $2, reason > "/dev/stderr"
      failed = 1
      exit 1
    }
    function invalid_backup(reason) {
      printf "install.sh: profile %s invalid backup row: %s: %s\n", profile, $2, reason > "/dev/stderr"
      failed = 1
      exit 1
    }
    function invalid_single(reason) {
      printf "install.sh: profile %s invalid single-provider row: %s %s: %s\n", profile, $2, $3, reason > "/dev/stderr"
      failed = 1
      exit 1
    }
    # The profile vocabulary is a conservative ceiling, not a capability probe.
    # A default remains subject to runtime verification before dispatch.
    function effort_error(effort, council,    v) {
      if (effort == "-") return ""
      v = effort
      sub(/^[^=]*=/, "", v)
      if (v ~ /^(none|minimal|low|medium|high)$/) return ""
      if (v == "xhigh" && council) return ""
      if (v ~ /^(xhigh|max|ultra|ultrathink|ultracode)$/) return "effort above high"
      return "invalid effort"
    }
    /^[[:space:]]*```/ { fenced = !fenced; next }
    fenced { next }
    /^##[[:space:]]+Quota pools([[:space:]]|$)/ { section = "pools"; next }
    /^##[[:space:]]+Backup ladder([[:space:]]|$)/ { section = "backups"; next }
    /^##[[:space:]]+Single-provider review([[:space:]]|$)/ { section = "single"; next }
    /^##[[:space:]]+Project management([[:space:]]|$)/ { section = "pm"; next }
    /^##[[:space:]]+/ { section = "roles"; next }
    section == "pm" { next }
    /^[[:space:]]*[|]/ {
      for (i = 1; i <= NF; i++) gsub(/^[[:space:]]+|[[:space:]]+$/, "", $i)
      if (section == "pools") {
        if (NF != 8 || $NF != "") invalid_pool("expected 6 cells")
        if ($2 == "pool" && $3 == "provider" && $4 == "models" && $5 == "window" && $6 == "soft-cap" && $7 == "reserve") next
        if ($2 ~ /^:?-+:?$/ && $3 ~ /^:?-+:?$/ && $4 ~ /^:?-+:?$/ && $5 ~ /^:?-+:?$/ && $6 ~ /^:?-+:?$/ && $7 ~ /^:?-+:?$/) next
        for (i = 2; i <= 7; i++) if ($i == "") invalid_pool("empty cell")
        if ($2 !~ /^[a-z0-9][a-z0-9-]*$/) invalid_pool("invalid pool")
        if ($2 in seen_pool) invalid_pool("duplicate pool")
        seen_pool[$2] = 1
        if ($3 !~ /^[A-Za-z0-9][A-Za-z0-9-]*$/) invalid_pool("invalid provider")
        if ($4 !~ /^[A-Za-z0-9*][A-Za-z0-9._\/*-]*$/) invalid_pool("invalid models")
        if ($5 !~ /^[1-9][0-9]*(h|d|w|mo)$/) invalid_pool("invalid window")
        if ($6 != "-" && $6 !~ /^[1-9][0-9]*$/) invalid_pool("invalid soft-cap")
        if ($7 != "-") {
          m = split($7, rlist, ",")
          if (m < 1) invalid_pool("invalid reserve")
          for (j = 1; j <= m; j++) {
            if (rlist[j] == "reviewer-esc") { esc_ignored = 1; continue }
            if (rlist[j] == "" || !(rlist[j] in known)) invalid_pool("invalid reserve")
          }
        }
        next
      }
      if (section == "backups") {
        if (NF != 9 || $NF != "") invalid_backup("expected 7 cells")
        if ($2 == "order" && $3 == "roles" && $4 == "provider" && $5 == "model" && $6 == "effort" && $7 == "family" && $8 == "privacy") next
        if ($2 ~ /^:?-+:?$/ && $3 ~ /^:?-+:?$/ && $4 ~ /^:?-+:?$/ && $5 ~ /^:?-+:?$/ && $6 ~ /^:?-+:?$/ && $7 ~ /^:?-+:?$/ && $8 ~ /^:?-+:?$/) next
        for (i = 2; i <= 8; i++) if ($i == "") invalid_backup("empty cell")
        if ($2 !~ /^[1-9][0-9]*$/) invalid_backup("invalid order")
        if ($2 in seen_order) invalid_backup("duplicate order")
        seen_order[$2] = 1
        if ($3 != "*") {
          m = split($3, blist, ",")
          if (m < 1) invalid_backup("invalid roles")
          for (j = 1; j <= m; j++) {
            if (blist[j] == "reviewer-esc") { esc_ignored = 1; continue }
            if (blist[j] == "" || !(blist[j] in dispatched)) invalid_backup("invalid roles")
          }
        }
        if ($4 !~ /^[A-Za-z0-9][A-Za-z0-9-]*$/) invalid_backup("invalid provider")
        if ($5 !~ /^[A-Za-z0-9][A-Za-z0-9._\/-]*$/) invalid_backup("invalid model")
        if ($6 !~ /^(-|[A-Za-z_]+=[A-Za-z0-9][A-Za-z0-9._-]*)$/) invalid_backup("invalid effort")
        if ($7 !~ /^[a-z0-9][a-z0-9-]*$/) invalid_backup("invalid family")
        if ($8 != "ok" && $8 != "trains") invalid_backup("invalid privacy")
        council_backup = ($3 ~ /^reviewer-[abc](,reviewer-[abc])*$/)
        if (effort_error($6, council_backup) != "") invalid_backup(effort_error($6, council_backup))
        next
      }
      if (section == "single") {
        if (NF != 7 || $NF != "") invalid_single("expected 5 cells")
        if ($2 == "provider" && $3 == "model" && $4 == "effort" && $5 == "family" && $6 == "privacy") next
        if ($2 ~ /^:?-+:?$/ && $3 ~ /^:?-+:?$/ && $4 ~ /^:?-+:?$/ && $5 ~ /^:?-+:?$/ && $6 ~ /^:?-+:?$/) next
        for (i = 2; i <= 6; i++) if ($i == "") invalid_single("empty cell")
        if ($2 !~ /^[A-Za-z0-9][A-Za-z0-9-]*$/) invalid_single("invalid provider")
        if ($3 !~ /^[A-Za-z0-9][A-Za-z0-9._\/-]*$/) invalid_single("invalid model")
        if ($4 !~ /^(-|[A-Za-z_]+=[A-Za-z0-9][A-Za-z0-9._-]*)$/) invalid_single("invalid effort")
        if ($5 !~ /^[a-z0-9][a-z0-9-]*$/) invalid_single("invalid family")
        if ($6 != "ok" && $6 != "trains") invalid_single("invalid privacy")
        if (effort_error($4, 1) != "") invalid_single(effort_error($4, 1))
        next
      }
      role = $2
      # reviewer-esc is retired (the review captain replaces escalation);
      # its rows stay readable but are never validated or rendered.
      if (role == "reviewer-esc") { esc_ignored = 1; next }
      if (!(role in known)) next
      if (NF != 9 || $NF != "") invalid("expected 7 cells")
      for (i = 2; i <= 8; i++) if ($i == "") invalid("empty cell")
      if ($3 != "primary" && $3 != "fallback" && $3 != "last-resort") invalid("invalid rung")
      if ($8 != "ok" && $8 != "trains") invalid("invalid privacy")
      mentioned[role] = 1
      advisory = (role == "driver" || role == "compaction")
      if (!(advisory && $4 == "-") && $4 !~ /^[A-Za-z0-9][A-Za-z0-9-]*$/) invalid("invalid provider")
      if (!(advisory && $5 == "-") && $5 !~ /^[A-Za-z0-9][A-Za-z0-9._\/-]*$/) invalid("invalid model")
      if ($6 !~ /^(-|[A-Za-z_]+=[A-Za-z0-9][A-Za-z0-9._-]*)$/) invalid("invalid effort")
      if (!(advisory && $7 == "-") && $7 !~ /^[a-z0-9][a-z0-9-]*$/) invalid("invalid family")
      if (effort_error($6, role ~ /^reviewer-[abc]$/) != "") invalid(effort_error($6, role ~ /^reviewer-[abc]$/))
      key = role SUBSEP $3
      if (key in seen) invalid("duplicate rung")
      seen[key] = 1
      if ($3 == "primary") {
        primary[role] = 1
        primary_fam[role] = $7
        primary_model[role] = $5
      }
      if (role ~ /^reviewer-[abc]$/ && $7 != "" && $7 != "-") review_fams[$7] = 1
      print $2 "|" $3 "|" $4 "|" $5 "|" $6 "|" $7 "|" $8
    }
    END {
      if (failed) exit 1
      for (i = 1; i <= n; i++) {
        role = ordered[i]
        if (!(role in primary)) {
          printf "install.sh: profile %s incomplete: %s\n", profile, role > "/dev/stderr"
          exit 1
        }
      }
      for (role in mentioned) {
        if ((role == "designer" || role == "planner") && !(role in primary)) {
          printf "install.sh: profile %s incomplete: %s\n", profile, role > "/dev/stderr"
          exit 1
        }
      }
      # Primary council seats use distinct models; authorship is audit-only.
      split("reviewer-a reviewer-b reviewer-c", seats, " ")
      for (i = 1; i <= 3; i++) {
        for (j = i + 1; j <= 3; j++) {
          if (primary_model[seats[i]] == primary_model[seats[j]]) {
            printf "install.sh: profile %s invariant violated: %s and %s share primary model %s\n", profile, seats[i], seats[j], primary_model[seats[i]] > "/dev/stderr"
            exit 1
          }
        }
      }
      if (esc_ignored && ENVIRON["PROFILE_WARN"] != "0") {
        printf "install.sh: profile %s: reviewer-esc rows ignored (role retired; captain replaces escalation)\n", profile > "/dev/stderr"
      }
    }
  ' "$1"
}

# Reuse canonical policy tables rather than maintaining a second model catalog.
# Connection selection never changes the canonical model/provider policy.
generate_dynamic_profile() {
  local prov_list="$1" policy="$SRC/providers/quad.md"
  printf '# Composable provider profile (%s)\n\n' "$prov_list"
  printf 'Selected connection preference: `%s` (preserved on refresh).\n\n' "$prov_list"
  printf 'Selection records connection preference without changing required provider paths; it is not an exclusive provider allowlist. Cross-provider roles retain the fixed shipped policy. Unavailable rungs are unreachable; never substitute excluded review or draft models.\n\n'
  # Skip only the shipped title, retaining its self-contained policy and tables.
  sed '1d' "$policy"
}

verify_target() {
  local v_errors=0
  local req file m_count=0 m_missing=0
  local mline v_prof_type="" v_prof_val="" v_prof_path=""
  printf 'verifying %s (%s):\n' "$TARGET_HOST" "$DEST"
  if [ ! -d "$DEST" ]; then
    printf '  [FAIL] destination directory missing: %s\n' "$DEST"
    return 1
  fi
  if [ ! -f "$MANIFEST" ] || [ -L "$MANIFEST" ]; then
    printf '  [FAIL] manifest missing: %s\n' "$MANIFEST"
    v_errors=$((v_errors + 1))
  else
    printf '  [OK] manifest: %s\n' "$MANIFEST"
    while IFS= read -r file || [ -n "$file" ]; do
      case "$file" in
        '# profile '*)
          if [ -z "$v_prof_type" ]; then
            v_prof_type="profile"
            v_prof_val="${file#'# profile '}"
          fi
          continue
          ;;
        '# profile-file '*)
          if [ -z "$v_prof_type" ]; then
            v_prof_type="profile-file"
            v_prof_val="${file#'# profile-file '}"
          fi
          continue
          ;;
        '# providers '*)
          if [ -z "$v_prof_type" ]; then
            v_prof_type="providers"
            v_prof_val="${file#'# providers '}"
          fi
          continue
          ;;
        ''|'#'*) continue ;;
      esac
      m_count=$((m_count + 1))
      if [ ! -f "$DEST/$file" ]; then
        printf '  [FAIL] manifest file missing: %s\n' "$file"
        v_errors=$((v_errors + 1))
        m_missing=$((m_missing + 1))
      fi
    done <"$MANIFEST"
    if [ "$m_missing" -eq 0 ]; then
      printf '  [OK] manifest files: all %d files verified\n' "$m_count"
    fi
    if [ -z "$v_prof_type" ] && [ "$m_count" -gt 0 ]; then
      v_prof_type="profile"
      v_prof_val="opencode-go"
    fi
    if [ -z "$v_prof_type" ] || [ -z "$v_prof_val" ]; then
      printf '  [FAIL] profile binding missing or unreadable: %s\n' "${v_prof_val:-<none>}"
      v_errors=$((v_errors + 1))
    elif [ "$v_prof_type" = "providers" ]; then
      PARSED_BAD_PROVIDER=""
      PARSED_PROVIDERS=""
      if ! parse_providers_list "$v_prof_val"; then
        printf '  [FAIL] profile binding invalid: %s\n' "$v_prof_val"
        v_errors=$((v_errors + 1))
      elif [ ! -f "$DEST/PROVIDERS.md" ] || [ ! -r "$DEST/PROVIDERS.md" ] ||
           ! validate_profile "$DEST/PROVIDERS.md" "providers:$PARSED_PROVIDERS" >/dev/null 2>&1; then
        printf '  [FAIL] profile binding invalid: %s\n' "$v_prof_val"
        v_errors=$((v_errors + 1))
      else
        printf '  [OK] profile binding: providers %s\n' "$v_prof_val"
      fi
    else
      if [ "$v_prof_type" = "profile" ]; then
        case "$v_prof_val" in
          ''|[!a-z0-9]*|*[!a-z0-9-]*)
            v_prof_path=""
            ;;
          *)
            v_prof_path="$SRC/providers/$v_prof_val.md"
            ;;
        esac
      else
        v_prof_path="$v_prof_val"
      fi
      if [ -z "$v_prof_path" ] || [ ! -f "$v_prof_path" ] || [ ! -r "$v_prof_path" ]; then
        printf '  [FAIL] profile binding missing or unreadable: %s\n' "$v_prof_val"
        v_errors=$((v_errors + 1))
      elif ! validate_profile "$v_prof_path" "$v_prof_val" >/dev/null 2>&1; then
        printf '  [FAIL] profile binding invalid: %s\n' "$v_prof_val"
        v_errors=$((v_errors + 1))
      else
        printf '  [OK] profile binding: %s\n' "$v_prof_val"
      fi
    fi
  fi
  for req in HARNESS.md PROVIDERS.md skills/oneshot/SKILL.md skills/council/SKILL.md; do
    if [ ! -f "$DEST/$req" ]; then
      printf '  [FAIL] required file missing: %s\n' "$req"
      v_errors=$((v_errors + 1))
    else
      printf '  [OK] required file: %s\n' "$req"
    fi
  done
  case "$TARGET_HOST" in
    opencode)
      oc_cfg_name="opencode.json"
      if [ -e "$DEST/opencode.jsonc" ] || [ -L "$DEST/opencode.jsonc" ]; then
        oc_cfg_name="opencode.jsonc"
      fi
      oc_rc=0
      opencode_instructions check "$DEST/$oc_cfg_name" || oc_rc=$?
      case "$oc_rc" in
        0) printf '  [OK] %s includes HARNESS.md and PROVIDERS.md\n' "$oc_cfg_name" ;;
        1) printf '  [WARN] opencode.json not found at %s/opencode.json; create it with {"instructions": ["%s/HARNESS.md", "%s/PROVIDERS.md"]} so OpenCode loads the harness\n' "$DEST" "$DEST" "$DEST" ;;
        3) printf '  [WARN] %s: %s not found; cannot check %s/%s for HARNESS.md and PROVIDERS.md\n' "$oc_cfg_name" "${HARNESS_PYTHON:-python3}" "$DEST" "$oc_cfg_name" ;;
        4) printf '  [WARN] %s is not a valid JSON/JSONC object; add ["%s/HARNESS.md", "%s/PROVIDERS.md"] to instructions in %s/%s\n' "$oc_cfg_name" "$DEST" "$DEST" "$DEST" "$oc_cfg_name" ;;
        5) printf '  [WARN] %s is not a regular file or is a broken/cyclic symlink; add ["%s/HARNESS.md", "%s/PROVIDERS.md"] to instructions in %s/%s\n' "$oc_cfg_name" "$DEST" "$DEST" "$DEST" "$oc_cfg_name" ;;
        *) printf '  [WARN] %s is missing HARNESS.md or PROVIDERS.md in instructions; add ["%s/HARNESS.md", "%s/PROVIDERS.md"] to instructions in %s/%s\n' "$oc_cfg_name" "$DEST" "$DEST" "$DEST" "$oc_cfg_name" ;;
      esac
      ;;
    codex)
      if [ ! -f "$DEST/AGENTS.md" ]; then
        printf '  [FAIL] required instruction file missing: AGENTS.md\n'
        v_errors=$((v_errors + 1))
      elif ! verify_combined_instructions "$DEST/AGENTS.md"; then
        printf '  [FAIL] instruction file missing harness or provider instructions: AGENTS.md\n'
        v_errors=$((v_errors + 1))
      else
        printf '  [OK] instruction wiring: AGENTS.md\n'
      fi
      ;;
    antigravity)
      for ag_rule in rules/HARNESS.md rules/PROVIDERS.md; do
        if [ ! -f "$DEST/$ag_rule" ]; then
          printf '  [FAIL] required instruction rule missing: %s\n' "$ag_rule"
          v_errors=$((v_errors + 1))
        elif [ "$(wc -c <"$DEST/$ag_rule")" -ge 24000 ]; then
          printf '  [FAIL] instruction rule exceeds 24000 bytes: %s\n' "$ag_rule"
          v_errors=$((v_errors + 1))
        elif ! verify_agy_rule "$DEST/$ag_rule"; then
          printf '  [FAIL] instruction rule missing trigger: always_on frontmatter: %s\n' "$ag_rule"
          v_errors=$((v_errors + 1))
        else
          printf '  [OK] instruction wiring: %s\n' "$ag_rule"
        fi
      done
      ;;
    claude)
      if [ ! -f "$DEST/CLAUDE.md" ]; then
        printf '  [FAIL] required instruction file missing: CLAUDE.md\n'
        v_errors=$((v_errors + 1))
      elif ! verify_combined_instructions "$DEST/CLAUDE.md"; then
        printf '  [FAIL] instruction file missing harness or provider instructions: CLAUDE.md\n'
        v_errors=$((v_errors + 1))
      else
        printf '  [OK] instruction wiring: CLAUDE.md\n'
      fi
      cs_rc=0
      claude_cost_settings check "$DEST/settings.json" || cs_rc=$?
      case "$cs_rc" in
        0) printf '  [OK] claude cost settings: %s\n' "$CLAUDE_COST_SETTINGS" ;;
        3) printf '  [WARN] %s not found; cannot check %s/settings.json for %s\n' "${HARNESS_PYTHON:-python3}" "$DEST" "$CLAUDE_COST_SETTINGS" ;;
        4) printf '  [WARN] %s/settings.json is not a JSON object; set %s by hand\n' "$DEST" "$CLAUDE_COST_SETTINGS" ;;
        5) printf '  [WARN] %s/settings.json is not a regular file or is a broken/cyclic symlink; set %s by hand\n' "$DEST" "$CLAUDE_COST_SETTINGS" ;;
        6) printf '  [WARN] %s/settings.json exists without promptCacheTtl "5m"; add it by hand\n' "$DEST" ;;
        1) printf '  [WARN] claude cost settings missing in %s/settings.json (%s); re-run install.sh --target claude\n' "$DEST" "$CLAUDE_COST_SETTINGS" ;;
        *) printf '  [WARN] could not check %s/settings.json; set %s by hand\n' "$DEST" "$CLAUDE_COST_SETTINGS" ;;
      esac
      ;;
  esac
  if [ ! -d "$DEST/state" ]; then
    printf '  [FAIL] shared state directory missing: %s/state\n' "$DEST"
    v_errors=$((v_errors + 1))
  elif [ "$TARGET_HOST" != "opencode" ] && [ "$DEST" != "$SHARED_OC_CANON" ] &&
       { [ ! -d "$SHARED_STATE" ] || [ "$(canonical_dest "$DEST/state")" != "$(canonical_dest "$SHARED_STATE")" ]; }; then
    printf '  [FAIL] state directory does not resolve to shared state (%s): %s/state\n' "$SHARED_STATE" "$DEST"
    v_errors=$((v_errors + 1))
  elif [ -L "$DEST/state/quota-ledger.tsv" ]; then
    printf '  [FAIL] quota-ledger.tsv cannot be a symlink: %s\n' "$DEST/state/quota-ledger.tsv"
    v_errors=$((v_errors + 1))
  elif [ -e "$DEST/state/quota-ledger.tsv" ] && { [ ! -f "$DEST/state/quota-ledger.tsv" ] || [ ! -r "$DEST/state/quota-ledger.tsv" ]; }; then
    printf '  [FAIL] quota-ledger.tsv is not a readable regular file: %s/state/quota-ledger.tsv\n' "$DEST"
    v_errors=$((v_errors + 1))
  elif [ ! -w "$DEST/state" ]; then
    printf '  [FAIL] shared state directory is not writable for quota-ledger.tsv: %s/state\n' "$DEST"
    v_errors=$((v_errors + 1))
  else
    printf '  [OK] shared state: %s/state (quota-ledger.tsv accessible)\n' "$DEST"
  fi
  [ "$v_errors" -eq 0 ]
}

if [ "$verify_mode" -eq 1 ]; then
  if verify_target; then
    exit 0
  else
    exit 1
  fi
fi

LEGACY_AGY_DIR=""
LEGACY_AGY_MANIFEST=""
if [ "$TARGET_HOST" = "antigravity" ]; then
  LEGACY_AGY_DIR="$DEST/plugins/oneshot-harness"
  LEGACY_AGY_MANIFEST="$LEGACY_AGY_DIR/.harness-manifest"
fi
read_prev_binding "$DEST" "$TARGET_HOST"
use_profile_file=0
use_providers=0
if [ "$profile_file_given" -eq 1 ]; then
  use_profile_file=1
elif [ "$providers_given" -eq 1 ]; then
  use_providers=1
elif [ "$profile_given" -eq 0 ]; then
  if [ "$prev_profile_file_present" -eq 1 ]; then
    use_profile_file=1
    profile_file_arg="$prev_profile_file"
  elif [ "$prev_providers_present" -eq 1 ]; then
    use_providers=1
    providers_arg="$prev_providers"
  elif [ "$prev_profile_present" -eq 1 ]; then
    profile="$prev_profile"
  fi
fi

TMP_MANIFEST="$DEST/.harness-manifest.$$.tmp"
staged_profile=""
dynamic_profile_tmp=""
ledger_tmp=""
state_migrating=""
state_migrating_orig=""
rendered_files=()
owned_locks=()
cleanup() {
  local lk
  rm -f -- "$TMP_MANIFEST" ${pf_token_file:+"$pf_token_file"} ${sr_token_file:+"$sr_token_file"} ${staged_profile:+"$staged_profile"} ${dynamic_profile_tmp:+"$dynamic_profile_tmp"} ${ledger_tmp:+"$ledger_tmp"}
  if [ "${#rendered_files[@]}" -gt 0 ]; then
    rm -f -- "${rendered_files[@]}"
  fi
  if [ -n "$state_migrating" ] && [ -d "$state_migrating" ] && [ ! -L "$state_migrating" ]; then
    if [ -n "$state_migrating_orig" ] && [ ! -e "$state_migrating_orig" ] && [ ! -L "$state_migrating_orig" ]; then
      mv -- "$state_migrating" "$state_migrating_orig" 2>/dev/null || true
    elif [ -n "$state_migrating_orig" ] && [ -L "$state_migrating_orig" ] &&
         { [ -e "$state_migrating/quota-ledger.tsv" ] || [ -L "$state_migrating/quota-ledger.tsv" ]; }; then
      rm -f -- "$state_migrating_orig" 2>/dev/null || true
      mv -- "$state_migrating" "$state_migrating_orig" 2>/dev/null || true
    fi
  fi
  if [ "${#owned_locks[@]}" -gt 0 ]; then
    for lk in "${owned_locks[@]}"; do
      if [ -n "$lk" ] && [ -d "$lk" ] && [ ! -L "$lk" ]; then
        rmdir "$lk" 2>/dev/null || true
      fi
    done
  fi
  if [ -n "$state_migrating_orig" ] && [ ! -L "$state_migrating_orig" ] &&
     [ -d "$state_migrating_orig/quota-ledger.lock" ] && [ ! -L "$state_migrating_orig/quota-ledger.lock" ]; then
    rmdir "$state_migrating_orig/quota-ledger.lock" 2>/dev/null || true
  fi
  if [ -n "$state_migrating" ] && [ -d "$state_migrating" ] && [ ! -L "$state_migrating" ]; then
    if [ -d "$state_migrating/quota-ledger.lock" ] && [ ! -L "$state_migrating/quota-ledger.lock" ]; then
      rmdir "$state_migrating/quota-ledger.lock" 2>/dev/null || true
    fi
    rmdir "$state_migrating" 2>/dev/null || true
  fi
}
trap cleanup EXIT

# Validate the binding before creating anything in DEST.
unknown_profile() {
  printf 'install.sh: unknown profile: %s (available: %s)\n' "$profile" "$(available_profiles)" >&2
  exit 2
}
if [ "$use_providers" -eq 1 ]; then
  PARSED_BAD_PROVIDER=""
  PARSED_PROVIDERS=""
  if ! parse_providers_list "$providers_arg"; then
    unknown_provider "${PARSED_BAD_PROVIDER:-$providers_arg}"
  fi
  providers_arg="$PARSED_PROVIDERS"
  dynamic_profile_tmp="$(mktemp "${TMPDIR:-/tmp}/harness-dyn-profile.XXXXXXXX")"
  chmod 0644 "$dynamic_profile_tmp"
  generate_dynamic_profile "$providers_arg" >"$dynamic_profile_tmp"
  PROFILE_FILE="$dynamic_profile_tmp"
  PROFILE_LABEL="providers:$providers_arg"
elif [ "$use_profile_file" -eq 1 ]; then
  case "$profile_file_arg" in
    *[[:cntrl:]]*)
      printf 'install.sh: invalid profile file path: %s\n' "$profile_file_arg" >&2
      exit 2
      ;;
  esac
  if [ ! -f "$profile_file_arg" ]; then
    printf 'install.sh: profile file not found: %s\n' "$profile_file_arg" >&2
    exit 2
  fi
  PROFILE_FILE="$(cd "$(dirname -- "$profile_file_arg")" && pwd -P)/$(basename -- "$profile_file_arg")"
  case "$PROFILE_FILE" in
    *[[:cntrl:]]*)
      printf 'install.sh: invalid profile file path: %s\n' "$PROFILE_FILE" >&2
      exit 2
      ;;
  esac
  PROFILE_LABEL="$PROFILE_FILE"
else
  case "$profile" in
    ''|[!a-z0-9]*|*[!a-z0-9-]*) unknown_profile ;;
  esac
  PROFILE_FILE="$SRC/providers/$profile.md"
  [ -f "$PROFILE_FILE" ] || unknown_profile
  PROFILE_LABEL="$profile"
fi
# Recognized required and advisory rows are validated; fenced examples are prose.
PROFILE_ROWS="$(PROFILE_WARN="$((1 - preflight_only))" validate_profile "$PROFILE_FILE" "$PROFILE_LABEL")" || exit 1

# Backlog tracker: explicit --pm, else the recorded binding, else the default
# a multi-target parent prompted for (internal HARNESS_PM_DEFAULT), else a
# one-time prompt on an interactive stdin, else github.
if [ "$pm_given" -eq 1 ]; then
  pm_value="$pm_arg"
elif [ "$prev_pm_present" -eq 1 ]; then
  valid_pm "$prev_pm" || unknown_pm "$prev_pm"
  pm_value="$prev_pm"
elif [ -n "${HARNESS_PM_DEFAULT:-}" ]; then
  valid_pm "$HARNESS_PM_DEFAULT" || unknown_pm "$HARNESS_PM_DEFAULT"
  pm_value="$HARNESS_PM_DEFAULT"
elif [ "$preflight_only" -eq 0 ] && [ -t 0 ]; then
  prompt_pm
  pm_value="$pm_arg"
else
  pm_value=github
fi

# Select by ladder order, even if the table rows were written out of order.
native_pin() {
  awk -F '|' -v seat="$1" '
    BEGIN { rank["primary"] = 1; rank["fallback"] = 2; rank["last-resort"] = 3 }
    $1 == seat && $3 == "opencode" {
      if (!best || rank[$2] < best) {
        best = rank[$2]
        pin = $4
        if ($5 ~ /^variant=/) pin = pin "#" substr($5, 9)
      }
    }
    END { if (best) print pin }
  ' <<<"$PROFILE_ROWS"
}

lock_age_seconds() {
  local d="$1" mtime="" now
  now="$(date +%s)"
  mtime="$(stat -c %Y "$d" 2>/dev/null || stat -f %m "$d" 2>/dev/null || printf '%s' "$now")"
  case "${mtime#-}" in
    ''|*[!0-9]*) mtime="$now" ;;
  esac
  printf '%d' "$((now - mtime))"
}

check_lock_path_struct() {
  local lockpath="$1"
  local lk_entries=()
  if [ ! -e "$lockpath" ] && [ ! -L "$lockpath" ]; then
    return 0
  fi
  if [ -L "$lockpath" ] || [ ! -d "$lockpath" ]; then
    printf 'install.sh: ledger lock path is not a directory: %s\n' "$lockpath" >&2
    exit 1
  fi
  shopt -s nullglob dotglob
  lk_entries=("$lockpath"/*)
  shopt -u nullglob dotglob
  if [ "${#lk_entries[@]}" -gt 0 ]; then
    printf 'install.sh: ledger lock directory is not empty: %s\n' "$lockpath" >&2
    exit 1
  fi
}

check_lock_path_preflight() {
  local lockpath="$1" _w
  if [ ! -e "$lockpath" ] && [ ! -L "$lockpath" ]; then
    return 0
  fi
  check_lock_path_struct "$lockpath"
  if [ "$(lock_age_seconds "$lockpath")" -le 60 ]; then
    for _w in 1 2 3; do
      sleep 0.1
      if [ ! -e "$lockpath" ] && [ ! -L "$lockpath" ]; then
        return 0
      fi
    done
    check_lock_path_struct "$lockpath"
    if { [ -e "$lockpath" ] || [ -L "$lockpath" ]; } && [ "$(lock_age_seconds "$lockpath")" -le 60 ]; then
      printf 'install.sh: quota ledger lock is active: %s\n' "$lockpath" >&2
      exit 1
    fi
  fi
}

acquire_ledger_lock() {
  local lockdir="$1" acquired=0 _w
  if mkdir "$lockdir" 2>/dev/null; then
    acquired=1
  else
    check_lock_path_struct "$lockdir"
    if [ -d "$lockdir" ] && [ "$(lock_age_seconds "$lockdir")" -gt 60 ]; then
      if ! rmdir "$lockdir" 2>/dev/null; then
        if [ -e "$lockdir" ] || [ -L "$lockdir" ]; then
          printf 'install.sh: ledger lock directory is not empty: %s\n' "$lockdir" >&2
          exit 1
        fi
      fi
      if mkdir "$lockdir" 2>/dev/null; then
        acquired=1
      fi
    fi
    if [ "$acquired" -eq 0 ]; then
      for _w in 1 2 3 4 5; do
        sleep 0.1
        if mkdir "$lockdir" 2>/dev/null; then
          acquired=1
          break
        fi
        check_lock_path_struct "$lockdir"
      done
    fi
  fi
  if [ "$acquired" -eq 0 ]; then
    printf 'install.sh: quota ledger lock is active: %s\n' "$lockdir" >&2
    exit 1
  fi
  owned_locks+=("$lockdir")
}

release_ledger_lock() {
  local lockdir="$1" idx
  rmdir "$lockdir"
  if [ "${#owned_locks[@]}" -gt 0 ]; then
    for idx in "${!owned_locks[@]}"; do
      if [ "${owned_locks[$idx]}" = "$lockdir" ]; then
        owned_locks[$idx]=""
      fi
    done
  fi
}

if [ ! -d "$SRC/agents" ] || [ ! -d "$SRC/skills" ] || [ ! -f "$SRC/AGENTS.md" ] ||
   [ ! -f "$SRC/NOTICE" ] || [ ! -f "$SRC/LICENSE" ]; then
  printf 'install.sh: expected agents/, skills/, AGENTS.md, NOTICE, and LICENSE under %s\n' "$SRC" >&2
  exit 1
fi

staged_profile="$(mktemp "${TMPDIR:-/tmp}/harness-profile.XXXXXXXX")"
cp -p "$PROFILE_FILE" "$staged_profile"
# render_profile <file> <tracker>: the profile with any previous
# "## Project management" section and trailing blank lines dropped, followed by
# a fresh trailing section naming the backlog tracker.
render_profile() {
  PM_VALUE="$2" awk '
    /^[[:space:]]*```/ { fenced = !fenced }
    !fenced && /^##[[:space:]]+Project management([[:space:]]|$)/ { skip = 1; next }
    !fenced && skip && /^##[[:space:]]+/ { skip = 0 }
    skip { next }
    /^[[:space:]]*$/ { blank++; next }
    {
      while (blank > 0) { print ""; blank-- }
      print
    }
    END {
      print ""
      print "## Project management"
      print ""
      print "backlog_tracker: " ENVIRON["PM_VALUE"]
    }
  ' "$1"
}
render_profile "$PROFILE_FILE" "$pm_value" >"$staged_profile"

srcs=()
rels=()
while IFS= read -r -d '' f; do
  srcs+=("$f")
  rels+=("${f#"$SRC"/}")
done < <(find "$SRC/agents" "$SRC/skills" -type f -print0)
srcs+=("$SRC/AGENTS.md")
rels+=("HARNESS.md")
srcs+=("$SRC/NOTICE")
rels+=("NOTICE")
srcs+=("$SRC/LICENSE")
rels+=("LICENSE")
srcs+=("$staged_profile")
rels+=("PROVIDERS.md")

if [ "$TARGET_HOST" = "codex" ]; then
  combined_doc="$(mktemp "${TMPDIR:-/tmp}/harness-codex-agents.XXXXXXXX")"
  chmod 0644 "$combined_doc"
  rendered_files+=("$combined_doc")
  { cat "$SRC/AGENTS.md"; printf '\n\n'; cat "$staged_profile"; } >"$combined_doc"
  if [ "$(wc -c <"$combined_doc")" -ge 32768 ]; then
    if [ "$preflight_only" -eq 0 ]; then
      printf 'note: compacting %s profile prose to fit 32768-byte host instruction limit\n' "$TARGET_HOST"
    fi
    { cat "$SRC/AGENTS.md"; printf '\n\n'; awk '/^[[:space:]]*```/ { f=!f; next } !f && (/^#/ || /^[[:space:]]*\|/ || /^backlog_tracker:/)' "$staged_profile"; } >"$combined_doc"
    if [ "$(wc -c <"$combined_doc")" -ge 32768 ]; then
      printf 'install.sh: %s combined instruction file exceeds 32768 bytes\n' "$TARGET_HOST" >&2
      exit 2
    fi
  fi
  srcs+=("$combined_doc")
  rels+=("AGENTS.md")
elif [ "$TARGET_HOST" = "claude" ]; then
  combined_doc="$(mktemp "${TMPDIR:-/tmp}/harness-claude-md.XXXXXXXX")"
  chmod 0644 "$combined_doc"
  rendered_files+=("$combined_doc")
  { cat "$SRC/AGENTS.md"; printf '\n\n'; cat "$staged_profile"; } >"$combined_doc"
  if [ "$(wc -c <"$combined_doc")" -ge 32768 ]; then
    if [ "$preflight_only" -eq 0 ]; then
      printf 'note: compacting %s profile prose to fit 32768-byte host instruction limit\n' "$TARGET_HOST"
    fi
    { cat "$SRC/AGENTS.md"; printf '\n\n'; awk '/^[[:space:]]*```/ { f=!f; next } !f && (/^#/ || /^[[:space:]]*\|/ || /^backlog_tracker:/)' "$staged_profile"; } >"$combined_doc"
    if [ "$(wc -c <"$combined_doc")" -ge 32768 ]; then
      printf 'install.sh: %s combined instruction file exceeds 32768 bytes\n' "$TARGET_HOST" >&2
      exit 2
    fi
  fi
  srcs+=("$combined_doc")
  rels+=("CLAUDE.md")
elif [ "$TARGET_HOST" = "antigravity" ]; then
  rule_harness="$(mktemp "${TMPDIR:-/tmp}/harness-agy-rule-h.XXXXXXXX")"
  chmod 0644 "$rule_harness"
  rendered_files+=("$rule_harness")
  { printf -- '---\ntrigger: always_on\n---\n\n'; cat "$SRC/AGENTS.md"; } >"$rule_harness"
  srcs+=("$rule_harness")
  rels+=("rules/HARNESS.md")

  rule_providers="$(mktemp "${TMPDIR:-/tmp}/harness-agy-rule-p.XXXXXXXX")"
  chmod 0644 "$rule_providers"
  rendered_files+=("$rule_providers")
  { printf -- '---\ntrigger: always_on\n---\n\n'; cat "$staged_profile"; } >"$rule_providers"
  if [ "$(wc -c <"$rule_harness")" -ge 24000 ] || [ "$(wc -c <"$rule_providers")" -ge 24000 ]; then
    printf 'install.sh: antigravity rule file exceeds 24000 bytes\n' >&2
    exit 2
  fi
  srcs+=("$rule_providers")
  rels+=("rules/PROVIDERS.md")

  srcs+=("$SRC/AGENTS.md")
  rels+=("skills/_harness/HARNESS.md")
  srcs+=("$staged_profile")
  rels+=("skills/_harness/PROVIDERS.md")
  srcs+=("$SRC/NOTICE")
  rels+=("skills/_harness/NOTICE")
  srcs+=("$SRC/LICENSE")
  rels+=("skills/_harness/LICENSE")
fi

# Render every agent before any destination mutation, including --force repairs.
for i in "${!rels[@]}"; do
  case "${rels[$i]}" in
    agents/*.md)
      seat="${rels[$i]#agents/}"
      seat="${seat%.md}"
      if [ "$TARGET_HOST" = "opencode" ]; then
        pin="$(native_pin "$seat")"
        if [ -z "$pin" ] && [ "$preflight_only" -eq 0 ]; then
          printf 'note: %s has no opencode rung; dispatch it through delegate_task only\n' "$seat"
        fi
        rendered="$(mktemp "${TMPDIR:-/tmp}/harness-agent.XXXXXXXX")"
        rendered_files+=("$rendered")
        cp -p "${srcs[$i]}" "$rendered"
        if ! NATIVE_PIN="$pin" awk '
          BEGIN { pin = ENVIRON["NATIVE_PIN"] }
          NR == 1 { frontmatter = ($0 == "---") }
          NR > 1 && frontmatter && $0 == "---" { frontmatter = 0 }
          { print }
          frontmatter && !inserted && /^mode: subagent$/ && pin != "" {
            print "model: " pin
            inserted = 1
          }
          END { if (pin != "" && !inserted) exit 1 }
        ' "${srcs[$i]}" >"$rendered"; then
          printf 'install.sh: cannot insert native pin: %s\n' "$seat" >&2
          exit 1
        fi
        srcs[$i]="$rendered"
      elif [ "$TARGET_HOST" = "antigravity" ]; then
        is_readonly=0
        case "$seat" in
          scout|reviewer-a|reviewer-b|reviewer-c)
            agy_tools="[read_file, run_command]"
            is_readonly=1
            ;;
          patch)
            agy_tools="[read_file, edit_file, write_file]"
            ;;
          implementer|implementer-deep|tester)
            agy_tools="[read_file, edit_file, write_file, run_command, manage_task, search_web]"
            ;;
          *)
            agy_tools="[read_file]"
            ;;
        esac
        rendered="$(mktemp "${TMPDIR:-/tmp}/harness-agent.XXXXXXXX")"
        rendered_files+=("$rendered")
        cp -p "${srcs[$i]}" "$rendered"
        SEAT_NAME="$seat" AGY_TOOLS="$agy_tools" IS_READONLY="$is_readonly" awk '
          NR == 1 && $0 == "---" { in_fm = 1; in_perm = 0; perm_block = ""; next }
          in_fm && /^description:[[:space:]]*/ {
            desc = $0
            sub(/^description:[[:space:]]*/, "", desc)
            in_perm = 0
            next
          }
          in_fm && /^permissions:[[:space:]]*$/ {
            in_perm = 1
            perm_block = $0 "\n"
            next
          }
          in_fm && $0 == "---" {
            in_fm = 0
            in_perm = 0
            print "---"
            print "name: " ENVIRON["SEAT_NAME"]
            print "description: " desc
            print "subagent: true"
            print "mainAgent: false"
            print "tools: " ENVIRON["AGY_TOOLS"]
            print "---"
            if (perm_block != "") {
              print ""
              print "## Permissions policy (self-enforced)"
              print ""
              if (ENVIRON["IS_READONLY"] == "1") {
                print "Antigravity cannot narrow run_command in frontmatter; this seat is strictly read-only and MUST only run read-only inspection commands permitted by the policy below."
                print ""
              }
              print "```yaml"
              printf "%s", perm_block
              print "```"
            }
            next
          }
          in_fm {
            if (in_perm) perm_block = perm_block $0 "\n"
            next
          }
          { print }
        ' "${srcs[$i]}" >"$rendered"
        srcs[$i]="$rendered"
      elif [ "$TARGET_HOST" = "claude" ]; then
        case "$seat" in
          scout|reviewer-a|reviewer-b|reviewer-c)
            cc_tools="Read, Glob, Grep, Bash"
            ;;
          patch)
            cc_tools="Read, Edit, Write, Glob, Grep"
            ;;
          implementer|implementer-deep|tester)
            cc_tools="Read, Edit, Write, Glob, Grep, Bash"
            ;;
          *)
            cc_tools="Read, Glob, Grep"
            ;;
        esac
        rendered="$(mktemp "${TMPDIR:-/tmp}/harness-agent.XXXXXXXX")"
        rendered_files+=("$rendered")
        cp -p "${srcs[$i]}" "$rendered"
        SEAT_NAME="$seat" CC_TOOLS="$cc_tools" awk '
          NR == 1 && $0 == "---" { in_fm = 1; in_perm = 0; perm_block = ""; next }
          in_fm && /^description:[[:space:]]*/ {
            desc = $0
            sub(/^description:[[:space:]]*/, "", desc)
            in_perm = 0
            next
          }
          in_fm && /^permissions:[[:space:]]*$/ {
            in_perm = 1
            perm_block = $0 "\n"
            next
          }
          in_fm && $0 == "---" {
            in_fm = 0
            in_perm = 0
            print "---"
            print "name: " ENVIRON["SEAT_NAME"]
            print "description: " desc
            print "tools: " ENVIRON["CC_TOOLS"]
            print "---"
            if (perm_block != "") {
              print ""
              print "## Permissions policy (self-enforced)"
              print ""
              print "```yaml"
              printf "%s", perm_block
              print "```"
            }
            next
          }
          in_fm {
            if (in_perm) perm_block = perm_block $0 "\n"
            next
          }
          { print }
        ' "${srcs[$i]}" >"$rendered"
        srcs[$i]="$rendered"
      fi
      ;;
  esac
done

if [ "$TARGET_HOST" = "antigravity" ]; then
  orig_count="${#rels[@]}"
  for ((i = 0; i < orig_count; i++)); do
    case "${rels[$i]}" in
      skills/_harness/SKILL.md|skills/_harness/*/SKILL.md)
        printf 'install.sh: unexpected SKILL.md under skills/_harness: %s\n' "${rels[$i]}" >&2
        exit 1
        ;;
      agents/*.md)
        srcs+=("${srcs[$i]}")
        rels+=("skills/_harness/${rels[$i]}")
        ;;
    esac
  done
fi

# Preflight: collect every target that already exists, before any mkdir or copy.
collisions=()
for i in "${!rels[@]}"; do
  target="$DEST/${rels[$i]}"
  if [ -e "$target" ] || [ -L "$target" ]; then
    collisions+=("$target")
  fi
done

# Preflight: walk every parent component of each target between $DEST_CANON and the
# file. mkdir -p follows a symlinked parent under $DEST, so a copy could land
# outside $DEST. Refuse (or repair under --force) before anything is copied.
# A parent component that exists as a regular file (not a directory, not a
# symlink) can never contain a target; refuse before anything is copied.
parent_links=()
parent_blocks=()
for i in "${!rels[@]}"; do
  target="$DEST/${rels[$i]}"
  parent="$(dirname "$target")"
  walk=0
  while [ "$parent" != "$DEST_CANON" ]; do
    walk=$((walk + 1))
    if [ "$walk" -gt 64 ]; then
      printf 'install.sh: parent walk did not converge: %s\n' "$parent" >&2
      exit 1
    fi
    case "$parent" in
      "$DEST_CANON"/*) ;;
      *) break ;;
    esac
    if [ -L "$parent" ]; then
      dup=0
      if [ "${#parent_links[@]}" -gt 0 ]; then
        for p in "${parent_links[@]}"; do
          if [ "$p" = "$parent" ]; then
            dup=1
            break
          fi
        done
      fi
      if [ "$dup" -eq 0 ]; then
        parent_links+=("$parent")
      fi
    elif [ -e "$parent" ] && [ ! -d "$parent" ]; then
      dup=0
      if [ "${#parent_blocks[@]}" -gt 0 ]; then
        for p in "${parent_blocks[@]}"; do
          if [ "$p" = "$parent" ]; then
            dup=1
            break
          fi
        done
      fi
      if [ "$dup" -eq 0 ]; then
        parent_blocks+=("$parent")
      fi
    fi
    parent="$(dirname "$parent")"
  done
done

if [ "$TARGET_HOST" = "opencode" ] || [ "$DEST" = "$SHARED_OC_CANON" ]; then
  if [ -L "$DEST/state" ]; then
    parent_links+=("$DEST/state")
  elif [ -e "$DEST/state" ] && [ ! -d "$DEST/state" ]; then
    parent_blocks+=("$DEST/state")
  fi
else
  if [ -L "$SHARED_STATE" ] || { [ -e "$SHARED_STATE" ] && [ ! -d "$SHARED_STATE" ]; }; then
    parent_blocks+=("$SHARED_STATE")
  elif [ -d "$SHARED_STATE" ]; then
    if [ -L "$SHARED_STATE/quota-ledger.tsv" ] || { [ -e "$SHARED_STATE/quota-ledger.tsv" ] && [ ! -f "$SHARED_STATE/quota-ledger.tsv" ]; }; then
      printf 'install.sh: ledger path is not a regular file: %s\n' "$SHARED_STATE/quota-ledger.tsv" >&2
      exit 1
    fi
    check_lock_path_struct "$SHARED_STATE/quota-ledger.lock"
  fi
  if [ -L "$DEST/state" ]; then
    if [ "$(readlink "$DEST/state")" != "$SHARED_STATE" ] && [ "$(canonical_dest "$DEST/state")" != "$SHARED_STATE" ]; then
      collisions+=("$DEST/state")
    fi
  elif [ -d "$DEST/state" ]; then
    shopt -s nullglob dotglob
    state_entries=("$DEST/state"/*)
    shopt -u nullglob dotglob
    if [ "${#state_entries[@]}" -gt 0 ]; then
      for se in "${state_entries[@]}"; do
        se_base="$(basename -- "$se")"
        case "$se_base" in
          quota-ledger.tsv)
            if [ -L "$se" ] || [ ! -f "$se" ]; then
              printf 'install.sh: ledger path is not a regular file: %s\n' "$se" >&2
              exit 1
            fi
            ;;
          quota-ledger.lock)
            check_lock_path_struct "$se"
            ;;
          *)
            printf 'install.sh: refusing to replace state directory containing non-ledger files: %s\n' "$DEST/state" >&2
            exit 1
            ;;
        esac
      done
      if [ "$force" -eq 0 ]; then
        collisions+=("$DEST/state")
      fi
    fi
  elif [ -e "$DEST/state" ]; then
    parent_blocks+=("$DEST/state")
  fi
fi

if [ "$TARGET_HOST" = "antigravity" ] && [ "$prune" -eq 1 ]; then
  if [ -L "$DEST/plugins" ]; then
    printf 'install.sh: refusing to prune through symlink: %s\n' "$DEST/plugins" >&2
    exit 1
  fi
  if [ -L "$LEGACY_AGY_DIR" ]; then
    printf 'install.sh: refusing to prune through symlink: %s\n' "$LEGACY_AGY_DIR" >&2
    exit 1
  fi
  if [ -d "$LEGACY_AGY_DIR" ]; then
    if [ -L "$LEGACY_AGY_MANIFEST" ] || { [ -e "$LEGACY_AGY_MANIFEST" ] && [ ! -f "$LEGACY_AGY_MANIFEST" ]; }; then
      printf 'install.sh: manifest path is not a regular file: %s\n' "$LEGACY_AGY_MANIFEST" >&2
      exit 1
    fi
    if [ -f "$LEGACY_AGY_MANIFEST" ]; then
      if [ -d "$LEGACY_AGY_DIR/state" ] && [ ! -L "$LEGACY_AGY_DIR/state" ]; then
        if [ -d "$SHARED_STATE" ] && [ ! -L "$SHARED_STATE" ]; then
          if [ -L "$SHARED_STATE/quota-ledger.tsv" ] || { [ -e "$SHARED_STATE/quota-ledger.tsv" ] && [ ! -f "$SHARED_STATE/quota-ledger.tsv" ]; }; then
            printf 'install.sh: ledger path is not a regular file: %s\n' "$SHARED_STATE/quota-ledger.tsv" >&2
            exit 1
          fi
          check_lock_path_struct "$SHARED_STATE/quota-ledger.lock"
        fi
        shopt -s nullglob dotglob
        legacy_state_entries=("$LEGACY_AGY_DIR/state"/*)
        shopt -u nullglob dotglob
        if [ "${#legacy_state_entries[@]}" -gt 0 ]; then
          for se in "${legacy_state_entries[@]}"; do
            se_base="$(basename -- "$se")"
            case "$se_base" in
              quota-ledger.tsv)
                if [ -L "$se" ] || [ ! -f "$se" ]; then
                  printf 'install.sh: ledger path is not a regular file: %s\n' "$se" >&2
                  exit 1
                fi
                ;;
              quota-ledger.lock)
                check_lock_path_struct "$se"
                ;;
              *)
                printf 'install.sh: refusing to replace state directory containing non-ledger files: %s\n' "$LEGACY_AGY_DIR/state" >&2
                exit 1
                ;;
            esac
          done
        fi
      elif [ ! -L "$LEGACY_AGY_DIR/state" ] && [ -e "$LEGACY_AGY_DIR/state" ]; then
        printf 'install.sh: parent path is not a directory: %s\n' "$LEGACY_AGY_DIR/state" >&2
        exit 1
      fi
    fi
  fi
fi

if [ "${#parent_blocks[@]}" -gt 0 ]; then
  for pb in "${parent_blocks[@]}"; do
    printf 'install.sh: parent path is not a directory: %s\n' "$pb" >&2
  done
  exit 1
fi

if [ "${#parent_links[@]}" -gt 0 ] && [ "$force" -eq 0 ]; then
  for pl in "${parent_links[@]}"; do
    printf 'install.sh: parent symlink under destination: %s\n' "$pl" >&2
  done
  exit 1
fi

if [ "${#collisions[@]}" -gt 0 ] && [ "$force" -eq 0 ]; then
  for c in "${collisions[@]}"; do
    printf 'collision: %s\n' "$c"
  done
  printf 'refusing to overwrite; rerun with --force\n'
  exit 1
fi

# Preflight: a target blocked by a directory can never be replaced by a file.
# Without --force this already aborts as a collision above; with --force
# refuse before anything is copied, leaving the manifest intact.
dir_targets=()
for i in "${!rels[@]}"; do
  target="$DEST/${rels[$i]}"
  if [ -d "$target" ] && [ ! -L "$target" ]; then
    dir_targets+=("$target")
  fi
done
if [ "${#dir_targets[@]}" -gt 0 ] && [ "$force" -eq 1 ]; then
  for dt in "${dir_targets[@]}"; do
    printf 'install.sh: directory at target cannot be replaced: %s\n' "$dt" >&2
  done
  exit 1
fi

if [ "$TARGET_HOST" != "opencode" ] && [ "$DEST" != "$SHARED_OC_CANON" ] &&
   [ -d "$DEST/state" ] && [ ! -L "$DEST/state" ]; then
  check_lock_path_preflight "$DEST/state/quota-ledger.lock"
  check_lock_path_preflight "$SHARED_STATE/quota-ledger.lock"
fi

if [ "$TARGET_HOST" = "antigravity" ] && [ "$prune" -eq 1 ] &&
   [ ! -L "$DEST/plugins" ] && [ ! -L "$LEGACY_AGY_DIR" ] && [ -d "$LEGACY_AGY_DIR" ] &&
   [ ! -L "$LEGACY_AGY_MANIFEST" ] && [ -f "$LEGACY_AGY_MANIFEST" ] &&
   [ -d "$LEGACY_AGY_DIR/state" ] && [ ! -L "$LEGACY_AGY_DIR/state" ]; then
  if [ "$LEGACY_AGY_DIR/state" != "$SHARED_STATE" ]; then
    check_lock_path_preflight "$LEGACY_AGY_DIR/state/quota-ledger.lock"
  fi
  check_lock_path_preflight "$SHARED_STATE/quota-ledger.lock"
fi

if [ "$preflight_only" -eq 1 ]; then
  exit 0
fi

# normalize_rel <entry>: canonical relative form used for both the ownership
# comparison and the unsafe-entry check. Strips a leading "./", collapses
# repeated slashes, and strips trailing slashes so that a manifest entry such
# as "./skills/oneshot/SKILL.md" is recognised as the file this run writes.
normalize_rel() {
  local r="$1"
  while case "$r" in ./*) true ;; *) false ;; esac; do
    r="${r#./}"
  done
  while case "$r" in *//*) true ;; *) false ;; esac; do
    r="${r//\/\//\/}"
  done
  while case "$r" in */) true ;; *) false ;; esac; do
    r="${r%/}"
  done
  printf '%s' "$r"
}

# owned <rel>: true when this run installs <rel>. Comparison uses normalized
# relative paths (./ and // stripped) and exact case matching so case-variant
# stale files are still pruned on case-sensitive filesystems.
norm_rels=()
for r in "${rels[@]}"; do
  norm_rels+=("$(normalize_rel "$r")")
done
owned() {
  local want r
  want="$(normalize_rel "$1")"
  for r in "${norm_rels[@]}"; do
    if [ "$r" = "$want" ]; then
      return 0
    fi
  done
  return 1
}

merge_ledgers() {
  awk -F'\t' '
    BEGIN { n = 0; want_header = 0 }
    $0 == "" { next }
    $1 == "pool" && $2 == "provider" && $3 == "exhausted_at" {
      want_header = 1
      next
    }
    $1 == "pool" && $2 == "window_start" { next }
    NF >= 6 && $1 != "" {
      k = $1
      e = $3 ""
      r = $4 ""
      if (!(k in seen)) {
        order[++n] = k
        seen[k] = 1
        best_r[k] = r
        best_e[k] = e
        best_line[k] = $0
      } else if (r > best_r[k] || (r == best_r[k] && e > best_e[k])) {
        best_r[k] = r
        best_e[k] = e
        best_line[k] = $0
      }
    }
    END {
      if (want_header) {
        print "pool\tprovider\texhausted_at\tretry_after\tsource_role\tnote"
      }
      for (i = 1; i <= n; i++) {
        print best_line[order[i]]
      }
    }
  ' "$@"
}

prune_manifest_entries() {
  local manifest_path="$1" base_dir="$2" check_owned="$3"
  local rel target prune_parent prune_unsafe
  while IFS= read -r rel || [ -n "$rel" ]; do
    [ -n "$rel" ] || continue
    case "$rel" in
      '#'*) continue ;;
    esac
    rel="$(normalize_rel "$rel")"
    [ -n "$rel" ] || continue
    case "$rel" in
      /*|..|../*|*/..|*/../*)
        printf 'install.sh: ignoring unsafe manifest entry: %s\n' "$rel" >&2
        continue
        ;;
    esac
    case "$rel" in
      state|state/*) continue ;;
    esac
    if [ "$check_owned" -eq 1 ] && owned "$rel"; then
      continue
    fi
    target="$base_dir/$rel"
    # Prune confinement: refuse to unlink through a symlinked parent, which
    # would delete a file outside $base_dir. Skip the entry instead.
    prune_parent="$(dirname "$target")"
    prune_unsafe=""
    while [ "$prune_parent" != "$base_dir" ]; do
      case "$prune_parent" in
        "$base_dir"/*) ;;
        *) prune_unsafe="$prune_parent"; break ;;
      esac
      if [ -L "$prune_parent" ]; then
        prune_unsafe="$prune_parent"
        break
      fi
      prune_parent="$(dirname "$prune_parent")"
    done
    if [ -n "$prune_unsafe" ]; then
      printf 'install.sh: refusing to prune through symlink: %s\n' "$target" >&2
      continue
    fi
    if [ -e "$target" ] || [ -L "$target" ]; then
      if [ ! -f "$target" ] && [ ! -L "$target" ]; then
        printf 'install.sh: skipping non-file prune target: %s\n' "$target" >&2
        continue
      fi
      rm -f -- "$target"
      pruned=$((pruned + 1))
    fi
  done <"$manifest_path"
}

installed=0
if [ "${#parent_links[@]}" -gt 0 ]; then
  # Repair shallowest-first: discovery order can list a nested parent before
  # its outer parent, and repairing the inner path first would act through
  # the outer symlink onto the outside tree. Sorting by depth ascending
  # repairs each outer parent first; the inner check then re-tests the
  # repaired tree and skips paths that no longer resolve to a symlink.
  sorted_parents="$(printf '%s\n' "${parent_links[@]}" | awk -F/ '{ print NF " " $0 }' | sort -n | cut -d' ' -f2-)"
  while IFS= read -r pl || [ -n "$pl" ]; do
    [ -n "$pl" ] || continue
    if [ -L "$pl" ]; then
      rm -f -- "$pl"
      mkdir -p "$pl"
    fi
  done <<<"$sorted_parents"
fi
mkdir -p "$DEST"
if [ "$TARGET_HOST" = "opencode" ] || [ "$DEST" = "$SHARED_OC_CANON" ]; then
  mkdir -p "$DEST/state"
else
  mkdir -p "$SHARED_STATE"
  if [ -d "$DEST/state" ] && [ ! -L "$DEST/state" ]; then
    acquire_ledger_lock "$SHARED_STATE/quota-ledger.lock"
    acquire_ledger_lock "$DEST/state/quota-ledger.lock"
    migrating_dir="$DEST/.state-migrating.$$"
    if [ -e "$migrating_dir" ] || [ -L "$migrating_dir" ]; then
      printf 'install.sh: migration staging path already exists: %s\n' "$migrating_dir" >&2
      exit 1
    fi
    state_migrating="$migrating_dir"
    state_migrating_orig="$DEST/state"
    mv -- "$DEST/state" "$state_migrating"
    if [ "${#owned_locks[@]}" -gt 0 ]; then
      for lk_idx in "${!owned_locks[@]}"; do
        if [ "${owned_locks[$lk_idx]}" = "$DEST/state/quota-ledger.lock" ]; then
          owned_locks[$lk_idx]="$state_migrating/quota-ledger.lock"
        fi
      done
    fi
    ln -snf "$SHARED_STATE" "$DEST/state"
    if [ -L "$state_migrating/quota-ledger.tsv" ] ||
       { [ -e "$state_migrating/quota-ledger.tsv" ] && [ ! -f "$state_migrating/quota-ledger.tsv" ]; }; then
      printf 'install.sh: ledger path is not a regular file: %s\n' "$DEST/state/quota-ledger.tsv" >&2
      exit 1
    fi
    if [ -f "$state_migrating/quota-ledger.tsv" ]; then
      merge_inputs=()
      if [ -f "$SHARED_STATE/quota-ledger.tsv" ]; then
        merge_inputs+=("$SHARED_STATE/quota-ledger.tsv")
      fi
      merge_inputs+=("$state_migrating/quota-ledger.tsv")
      ledger_tmp="$SHARED_STATE/.quota-ledger.$$.tmp"
      rm -f -- "$ledger_tmp"
      merge_ledgers "${merge_inputs[@]}" >"$ledger_tmp"
      chmod 0644 "$ledger_tmp"
      mv -f -- "$ledger_tmp" "$SHARED_STATE/quota-ledger.tsv"
      ledger_tmp=""
      rm -f -- "$state_migrating/quota-ledger.tsv"
    fi
    release_ledger_lock "$state_migrating/quota-ledger.lock"
    rmdir "$state_migrating"
    state_migrating=""
    state_migrating_orig=""
    release_ledger_lock "$SHARED_STATE/quota-ledger.lock"
  elif [ -L "$DEST/state" ]; then
    if [ "$(readlink "$DEST/state")" != "$SHARED_STATE" ]; then
      rm -f -- "$DEST/state"
      ln -snf "$SHARED_STATE" "$DEST/state"
    fi
  else
    ln -snf "$SHARED_STATE" "$DEST/state"
  fi
fi
for i in "${!rels[@]}"; do
  target="$DEST/${rels[$i]}"
  mkdir -p "$(dirname "$target")"
  # cp -p follows a destination symlink and would write outside DEST; unlink first.
  if [ -e "$target" ] || [ -L "$target" ]; then
    rm -f -- "$target"
  fi
  cp -p "${srcs[$i]}" "$target"
  installed=$((installed + 1))
done

if [ "$TARGET_HOST" = "opencode" ]; then
  oc_cfg_name="opencode.json"
  if [ -e "$DEST/opencode.jsonc" ] || [ -L "$DEST/opencode.jsonc" ]; then
    oc_cfg_name="opencode.jsonc"
  fi
  oc_rc=0
  opencode_instructions apply "$DEST/$oc_cfg_name" || oc_rc=$?
  case "$oc_rc" in
    0) ;;
    3) printf 'warning: %s not found; %s/%s left unchanged (add ["%s/HARNESS.md", "%s/PROVIDERS.md"] to instructions by hand)\n' "${HARNESS_PYTHON:-python3}" "$DEST" "$oc_cfg_name" "$DEST" "$DEST" >&2 ;;
    4) printf 'warning: %s/%s is not a valid JSON/JSONC object; left unchanged (add ["%s/HARNESS.md", "%s/PROVIDERS.md"] to instructions by hand)\n' "$DEST" "$oc_cfg_name" "$DEST" "$DEST" >&2 ;;
    5) printf 'warning: %s/%s is not a regular file or is a broken/cyclic symlink; left unchanged (add ["%s/HARNESS.md", "%s/PROVIDERS.md"] to instructions by hand)\n' "$DEST" "$oc_cfg_name" "$DEST" "$DEST" >&2 ;;
    6) printf 'warning: %s/%s has a non-array instructions value; left unchanged (add ["%s/HARNESS.md", "%s/PROVIDERS.md"] to instructions by hand)\n' "$DEST" "$oc_cfg_name" "$DEST" "$DEST" >&2 ;;
    7) printf 'warning: %s/%s is a symlink and was left unchanged; add ["%s/HARNESS.md", "%s/PROVIDERS.md"] to instructions by hand\n' "$DEST" "$oc_cfg_name" "$DEST" "$DEST" >&2 ;;
    *) printf 'warning: could not update %s/%s; left unchanged (add ["%s/HARNESS.md", "%s/PROVIDERS.md"] to instructions by hand)\n' "$DEST" "$oc_cfg_name" "$DEST" "$DEST" >&2 ;;
  esac
fi

if [ "$TARGET_HOST" = "claude" ]; then
  cs_rc=0
  claude_cost_settings apply "$DEST/settings.json" || cs_rc=$?
  case "$cs_rc" in
    0) ;;
    3) printf 'warning: %s not found; %s/settings.json left unchanged (set %s by hand)\n' "${HARNESS_PYTHON:-python3}" "$DEST" "$CLAUDE_COST_SETTINGS" >&2 ;;
    4) printf 'warning: %s/settings.json is not a JSON object; left unchanged (set %s by hand)\n' "$DEST" "$CLAUDE_COST_SETTINGS" >&2 ;;
    5) printf 'warning: %s/settings.json is not a regular file or is a broken/cyclic symlink; left unchanged (set %s by hand)\n' "$DEST" "$CLAUDE_COST_SETTINGS" >&2 ;;
    6) printf 'warning: %s/settings.json exists and was left unchanged; add "promptCacheTtl": "5m" by hand to cut Claude child-session cache cost\n' "$DEST" >&2 ;;
    *) printf 'warning: could not create %s/settings.json (set %s by hand)\n' "$DEST" "$CLAUDE_COST_SETTINGS" >&2 ;;
  esac
fi

if harness_sha="$(git -C "$SRC" rev-parse --short HEAD 2>/dev/null)"; then
  :
else
  harness_sha="unknown"
fi
prev_sha=""
prev_manifest_present=0
if [ -n "$PREV_MANIFEST_SOURCE" ] && [ -f "$PREV_MANIFEST_SOURCE" ]; then
  prev_manifest_present=1
  while IFS= read -r mline || [ -n "$mline" ]; do
    case "$mline" in
      '# harness '*) prev_sha="${mline#'# harness '}"; break ;;
    esac
  done <"$PREV_MANIFEST_SOURCE"
  if [ -z "$prev_sha" ]; then
    prev_sha="unknown"
  fi
fi

if [ "$prune" -eq 1 ]; then
  had_any_manifest=0
  if [ -f "$MANIFEST" ]; then
    had_any_manifest=1
  elif [ "$TARGET_HOST" = "antigravity" ] &&
       [ ! -L "$DEST/plugins" ] && [ ! -L "$LEGACY_AGY_DIR" ] && [ -d "$LEGACY_AGY_DIR" ] &&
       [ ! -L "$LEGACY_AGY_MANIFEST" ] && [ -f "$LEGACY_AGY_MANIFEST" ]; then
    had_any_manifest=1
  fi
  if [ "$had_any_manifest" -eq 0 ]; then
    printf 'no previous manifest; prune skipped\n'
  else
    pruned=0
    if [ -f "$MANIFEST" ]; then
      prune_manifest_entries "$MANIFEST" "$DEST" 1
    fi
    if [ "$TARGET_HOST" = "antigravity" ] &&
       [ ! -L "$DEST/plugins" ] && [ ! -L "$LEGACY_AGY_DIR" ] && [ -d "$LEGACY_AGY_DIR" ] &&
       [ ! -L "$LEGACY_AGY_MANIFEST" ] && [ -f "$LEGACY_AGY_MANIFEST" ]; then
      if [ -L "$LEGACY_AGY_DIR/state" ]; then
        rm -f -- "$LEGACY_AGY_DIR/state"
      elif [ -d "$LEGACY_AGY_DIR/state" ] && [ "$LEGACY_AGY_DIR/state" != "$SHARED_STATE" ]; then
        acquire_ledger_lock "$SHARED_STATE/quota-ledger.lock"
        acquire_ledger_lock "$LEGACY_AGY_DIR/state/quota-ledger.lock"
        if [ -L "$LEGACY_AGY_DIR/state/quota-ledger.tsv" ] ||
           { [ -e "$LEGACY_AGY_DIR/state/quota-ledger.tsv" ] && [ ! -f "$LEGACY_AGY_DIR/state/quota-ledger.tsv" ]; }; then
          printf 'install.sh: ledger path is not a regular file: %s\n' "$LEGACY_AGY_DIR/state/quota-ledger.tsv" >&2
          exit 1
        fi
        if [ -f "$LEGACY_AGY_DIR/state/quota-ledger.tsv" ]; then
          merge_inputs=()
          if [ -f "$SHARED_STATE/quota-ledger.tsv" ]; then
            merge_inputs+=("$SHARED_STATE/quota-ledger.tsv")
          fi
          merge_inputs+=("$LEGACY_AGY_DIR/state/quota-ledger.tsv")
          ledger_tmp="$SHARED_STATE/.quota-ledger.$$.tmp"
          rm -f -- "$ledger_tmp"
          merge_ledgers "${merge_inputs[@]}" >"$ledger_tmp"
          chmod 0644 "$ledger_tmp"
          mv -f -- "$ledger_tmp" "$SHARED_STATE/quota-ledger.tsv"
          ledger_tmp=""
          rm -f -- "$LEGACY_AGY_DIR/state/quota-ledger.tsv"
        fi
        release_ledger_lock "$LEGACY_AGY_DIR/state/quota-ledger.lock"
        release_ledger_lock "$SHARED_STATE/quota-ledger.lock"
        rmdir "$LEGACY_AGY_DIR/state" 2>/dev/null || true
      fi
      prune_manifest_entries "$LEGACY_AGY_MANIFEST" "$LEGACY_AGY_DIR" 0
      rm -f -- "$LEGACY_AGY_MANIFEST"
      find -P "$LEGACY_AGY_DIR" -depth -type d -exec rmdir {} \; 2>/dev/null || true
      rmdir "$DEST/plugins" 2>/dev/null || true
    fi
    printf 'pruned %d stale file(s)\n' "$pruned"
  fi
fi

# Retired seats: a manifest-owned file for a removed role is deleted even
# without --prune, so no stale contract keeps advertising the role.
RETIRED_RELS="agents/reviewer-esc.md skills/_harness/agents/reviewer-esc.md"
if [ -f "$MANIFEST" ] && [ ! -L "$MANIFEST" ]; then
  while IFS= read -r rel || [ -n "$rel" ]; do
    case "$rel" in
      ''|'#'*) continue ;;
    esac
    rel="$(normalize_rel "$rel")"
    retired=0
    for retired_rel in $RETIRED_RELS; do
      [ "$rel" = "$retired_rel" ] && retired=1
    done
    [ "$retired" -eq 1 ] || continue
    owned "$rel" && continue
    target="$DEST/$rel"
    retired_parent="$(dirname "$target")"
    retired_unsafe=0
    while [ "$retired_parent" != "$DEST" ]; do
      if [ -L "$retired_parent" ]; then
        retired_unsafe=1
        break
      fi
      retired_parent="$(dirname "$retired_parent")"
    done
    if [ "$retired_unsafe" -eq 1 ]; then
      printf 'install.sh: refusing to remove retired file through symlink: %s\n' "$target" >&2
      continue
    fi
    if [ -L "$target" ] || [ -f "$target" ]; then
      rm -f -- "$target"
      printf 'removed retired file: %s\n' "$rel"
    fi
  done <"$MANIFEST"
fi

: >"$TMP_MANIFEST"
printf '# harness %s\n' "$harness_sha" >>"$TMP_MANIFEST"
if [ "$use_providers" -eq 1 ]; then
  printf '# providers %s\n' "$providers_arg" >>"$TMP_MANIFEST"
elif [ "$use_profile_file" -eq 1 ]; then
  printf '# profile-file %s\n' "$PROFILE_FILE" >>"$TMP_MANIFEST"
else
  printf '# profile %s\n' "$profile" >>"$TMP_MANIFEST"
fi
printf '# pm %s\n' "$pm_value" >>"$TMP_MANIFEST"
for rel in "${rels[@]}"; do
  printf '%s\n' "$rel" >>"$TMP_MANIFEST"
done
mv -f -- "$TMP_MANIFEST" "$MANIFEST"

if [ "$prev_manifest_present" -eq 1 ] && [ "$prev_sha" != "$harness_sha" ]; then
  printf 'harness updated: %s -> %s\n' "$prev_sha" "$harness_sha"
fi

if [ "$profile_given" -eq 0 ] && [ "$profile_file_given" -eq 0 ] && [ "$providers_given" -eq 0 ] && [ "$prev_profile_legacy" -eq 1 ]; then
  printf 'profile: opencode-go (previous install predates profiles)\n'
fi

if [ "$prev_providers_present" -eq 1 ]; then
  prev_binding="providers:$prev_providers"
elif [ "$prev_profile_file_present" -eq 1 ]; then
  prev_binding="$prev_profile_file"
else
  prev_binding="$prev_profile"
fi
if [ "$use_providers" -eq 1 ]; then
  cur_binding="providers:$providers_arg"
elif [ "$use_profile_file" -eq 1 ]; then
  cur_binding="$PROFILE_FILE"
else
  cur_binding="$profile"
fi
if { [ "$profile_given" -eq 1 ] || [ "$profile_file_given" -eq 1 ] || [ "$providers_given" -eq 1 ]; } &&
   [ -n "$prev_binding" ] && [ "$prev_binding" != "$cur_binding" ]; then
  printf 'profile changed: %s -> %s\n' "$prev_binding" "$cur_binding"
fi

printf 'installed %d files into %s (harness instructions at %s)\n' "$installed" "$DEST" "$DEST/HARNESS.md"
if [ "$target_given" -eq 0 ] && { { [ -n "${T3_USERDATA_DIR:-}" ] && [ -d "$T3_USERDATA_DIR" ]; } || [ -d "${HOME:-}/.t3/userdata" ]; }; then
  printf "tip: T3 Code detected; pass '--target all' to install across all T3-connected providers (Antigravity, Codex, OpenCode, Claude).\n"
fi
