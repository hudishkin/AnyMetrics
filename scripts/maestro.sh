#!/bin/sh
# Build for an API env and run Maestro UI tests.
#
# Usage:
#   ./scripts/maestro.sh local                 # build + full suite
#   ./scripts/maestro.sh stage --auth          # build + authenticated only
#   ./scripts/maestro.sh prod --guest          # build + guest (no auth/pro)
#   ./scripts/maestro.sh stage --pro           # build + Pro-account flows
#   ./scripts/maestro.sh local --all           # build + everything (default)
#   ./scripts/maestro.sh https://api… --auth
#   ./scripts/maestro.sh stage --skip-build --auth
#   ./scripts/maestro.sh local --build-only
#   ./scripts/maestro.sh local --tags smoke,metric
#   ./scripts/maestro.sh local --auth -- .maestro/profile_topup.yaml
#
# Envs: local | stage | prod | <http(s) URL>
# Suites: --all | --auth | --pro | --guest | --tags a,b
#
# Secrets: .env → MAESTRO_SESSION_TOKEN / MAESTRO_USER_ID (Free),
#          MAESTRO_PRO_SESSION_TOKEN / MAESTRO_PRO_USER_ID (Pro).
# TEAM_ID / OAuth: generate.sh if present, else exported TUIST_*.
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DERIVED_DATA="${MAESTRO_DERIVED_DATA:-$ROOT/DerivedData}"
APP_PATH="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/AnyMetrics.app"
STAMP_FILE="$DERIVED_DATA/maestro-expected-api-url"
LOCAL_URL="http://localhost:3000"
STAGE_URL="https://stage.api.anymetrics.app"
PROD_URL="https://api.anymetrics.app"

usage() {
  sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

ENV_ARG=""
SUITE="all"
DO_BUILD=1
SKIP_GENERATE=0
TAGS=""
PASSTHRU=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help) usage 0 ;;
    --build-only)
      DO_BUILD=1
      SUITE="none"
      shift
      ;;
    --skip-build|--test-only)
      DO_BUILD=0
      shift
      ;;
    --skip-generate)
      SKIP_GENERATE=1
      shift
      ;;
    --all)
      SUITE="all"
      shift
      ;;
    --auth|--authenticated)
      SUITE="auth"
      shift
      ;;
    --pro)
      SUITE="pro"
      shift
      ;;
    --guest|--no-auth)
      SUITE="guest"
      shift
      ;;
    --tags)
      shift
      [ -n "${1:-}" ] || { echo "--tags needs a value (e.g. smoke,metric)" >&2; exit 1; }
      SUITE="tags"
      TAGS="$1"
      shift
      ;;
    --)
      shift
      PASSTHRU="$*"
      break
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage 1
      ;;
    *)
      if [ -n "$ENV_ARG" ]; then
        echo "Unexpected argument: $1" >&2
        usage 1
      fi
      ENV_ARG="$1"
      shift
      ;;
  esac
done

resolve_api_url() {
  case "$1" in
    local|localhost) echo "$LOCAL_URL" ;;
    stage) echo "$STAGE_URL" ;;
    prod|production) echo "$PROD_URL" ;;
    http://*|https://*) echo "$1" ;;
    "")
      echo "Pass an env: local | stage | prod | <https://…>" >&2
      usage 1
      ;;
    *)
      echo "Env must be local, stage, prod, or an http(s) URL. Got: $1" >&2
      exit 1
      ;;
  esac
}

load_generate_exports() {
  if [ -f generate.sh ]; then
    eval "$(sed -nE 's/^[[:space:]]*(export[[:space:]]+TUIST_[A-Z0-9_]+=.*)/\1/p' generate.sh)"
    return
  fi
  if [ -n "${TUIST_TEAM_ID:-}" ]; then
    echo "generate.sh not found — using TUIST_* from the environment." >&2
    return
  fi
  echo "generate.sh not found and TUIST_TEAM_ID is unset." >&2
  echo "Run:" >&2
  echo "  export TUIST_TEAM_ID=…" >&2
  echo "  export TUIST_GITHUB_CLIENT_ID=…" >&2
  echo "  export TUIST_GOOGLE_CLIENT_ID=…" >&2
  echo "  ./scripts/maestro.sh local" >&2
  exit 1
}

resolve_device_udid() {
  requested="${MAESTRO_DEVICE:-}"
  udid=""

  if [ -n "$requested" ]; then
    if echo "$requested" | grep -Eq '^[0-9A-Fa-f-]{36}$'; then
      udid="$requested"
    else
      udid="$(xcrun simctl list devices available \
        | sed -nE "s/.*${requested} \(([0-9A-Fa-f-]{36})\).*/\1/p" \
        | head -1)"
    fi
  fi

  if [ -z "$udid" ]; then
    udid="$(xcrun simctl list devices booted \
      | sed -nE 's/.*iPhone[^()]* \(([0-9A-Fa-f-]{36})\).*/\1/p' \
      | head -1)"
  fi

  if [ -z "$udid" ]; then
    name="${MAESTRO_DEVICE:-iPhone 16 Pro}"
    udid="$(xcrun simctl list devices available \
      | sed -nE "s/.*${name} \(([0-9A-Fa-f-]{36})\).*/\1/p" \
      | head -1)"
    if [ -z "$udid" ]; then
      udid="$(xcrun simctl list devices available \
        | sed -nE 's/.*iPhone[^()]* \(([0-9A-Fa-f-]{36})\).*/\1/p' \
        | head -1)"
    fi
  fi

  if [ -z "$udid" ]; then
    echo "No iOS Simulator found." >&2
    exit 1
  fi

  state="$(xcrun simctl list devices \
    | sed -nE "s/.*\(${udid}\) \((Booted|Shutdown|Shutting Down)\).*/\1/p" \
    | head -1)"
  if [ "$state" != "Booted" ]; then
    echo "Booting simulator $udid…" >&2
    xcrun simctl boot "$udid" 2>/dev/null || true
    open -a Simulator --args -CurrentDeviceUDID "$udid" >/dev/null 2>&1 || true
    i=0
    while [ "$i" -lt 60 ]; do
      state="$(xcrun simctl list devices \
        | sed -nE "s/.*\(${udid}\) \((Booted|Shutdown|Shutting Down)\).*/\1/p" \
        | head -1)"
      [ "$state" = "Booted" ] && break
      i=$((i + 1))
      sleep 1
    done
  fi

  echo "$udid"
}

build_app() {
  api_url="$1"
  echo "Builder API: $api_url" >&2

  load_generate_exports
  export TUIST_BUILDER_API_URL="$api_url"

  if [ "$SKIP_GENERATE" -eq 0 ]; then
    if ! command -v tuist >/dev/null 2>&1; then
      echo "tuist not found. Install Tuist, then retry." >&2
      exit 1
    fi
    echo "tuist install + generate…" >&2
    tuist install
    tuist generate --no-open
  else
    echo "Skipping tuist generate (--skip-generate)." >&2
  fi

  echo "Simulator: $DEVICE_UDID" >&2
  echo "xcodebuild Debug → $DERIVED_DATA …" >&2
  xcodebuild \
    -workspace AnyMetrics.xcworkspace \
    -scheme AnyMetrics \
    -configuration Debug \
    -destination "platform=iOS Simulator,id=$DEVICE_UDID" \
    -derivedDataPath "$DERIVED_DATA" \
    -quiet \
    build

  if [ ! -d "$APP_PATH" ]; then
    echo "Build failed: missing $APP_PATH" >&2
    exit 1
  fi

  echo "Installing $APP_PATH" >&2
  xcrun simctl install "$DEVICE_UDID" "$APP_PATH"

  mkdir -p "$DERIVED_DATA"
  printf '%s\n' "$api_url" > "$STAMP_FILE"

  actual="$(/usr/libexec/PlistBuddy -c 'Print :BuilderAPIURL' "$APP_PATH/Info.plist" 2>/dev/null || true)"
  echo "BuilderAPIURL in app: ${actual:-<missing>}" >&2
  if [ "$actual" != "$api_url" ]; then
    echo "Expected BuilderAPIURL=$api_url after generate+build." >&2
    exit 1
  fi
}

run_maestro() {
  if [ -f .env ]; then
    set -a
    # shellcheck disable=SC1091
    . ./.env
    set +a
  fi

  export PATH="${PATH}:${HOME}/.maestro/bin"
  export MAESTRO_CLI_NO_ANALYTICS="${MAESTRO_CLI_NO_ANALYTICS:-1}"
  export MAESTRO_CLI_ANALYSIS_NOTIFICATION_DISABLED="${MAESTRO_CLI_ANALYSIS_NOTIFICATION_DISABLED:-true}"

  if ! command -v maestro >/dev/null 2>&1; then
    echo "maestro not found. Install: curl -Ls \"https://get.maestro.mobile.dev\" | bash" >&2
    exit 1
  fi

  if [ -d "$APP_PATH" ]; then
    echo "Installing $APP_PATH" >&2
    xcrun simctl install "$DEVICE_UDID" "$APP_PATH"
  else
    echo "Warning: $APP_PATH missing — using whatever is already on the simulator." >&2
  fi

  expected="${MAESTRO_EXPECTED_API_URL:-}"
  if [ -z "$expected" ] && [ -f "$STAMP_FILE" ]; then
    expected="$(tr -d '\n' < "$STAMP_FILE")"
  fi
  expected="${expected:-$API_URL}"

  container="$(xcrun simctl get_app_container "$DEVICE_UDID" app.anymetrics.AnyMetrics 2>/dev/null || true)"
  if [ -n "$container" ]; then
    actual="$(/usr/libexec/PlistBuddy -c 'Print :BuilderAPIURL' "$container/Info.plist" 2>/dev/null || true)"
    echo "BuilderAPIURL in installed app: ${actual:-<missing>}" >&2
    if [ -z "$actual" ] || [ "$actual" = '$(BUILDER_API_URL)' ] || [ "$actual" != "$expected" ]; then
      echo "Expected BuilderAPIURL=$expected." >&2
      echo "Rebuild: ./scripts/maestro.sh local|stage|prod" >&2
      exit 1
    fi
  fi

  has_auth=0
  if [ -n "${MAESTRO_SESSION_TOKEN:-}" ] && [ -n "${MAESTRO_USER_ID:-}" ]; then
    has_auth=1
    echo "Auth env: MAESTRO_SESSION_TOKEN/USER_ID present (token len=${#MAESTRO_SESSION_TOKEN})" >&2
  fi
  has_pro=0
  if [ -n "${MAESTRO_PRO_SESSION_TOKEN:-}" ] && [ -n "${MAESTRO_PRO_USER_ID:-}" ]; then
    has_pro=1
    echo "Pro env: MAESTRO_PRO_SESSION_TOKEN/USER_ID present (token len=${#MAESTRO_PRO_SESSION_TOKEN})" >&2
  fi

  require_auth() {
    if [ "$has_auth" -eq 0 ]; then
      echo "Set MAESTRO_SESSION_TOKEN and MAESTRO_USER_ID in .env (see .env.example)." >&2
      exit 1
    fi
  }
  require_pro() {
    if [ "$has_pro" -eq 0 ]; then
      echo "Set MAESTRO_PRO_SESSION_TOKEN and MAESTRO_PRO_USER_ID in .env (see .env.example)." >&2
      exit 1
    fi
  }

  if [ -n "$PASSTHRU" ]; then
    case " $PASSTHRU " in
      *authenticated*|*signed_in.yaml*|*profile_signed_in*|*profile_topup*|*metric_menu_signed_in*|*gallery_pro_signed_in*|*metric_analytics_signed_in*|*generate_example*)
        require_auth
        ;;
    esac
    case " $PASSTHRU " in
      *signed_in_pro*|*profile_pro*|*metric_analytics_pro*|*gallery_pro_add*|*--include-tags*pro*)
        require_pro
        ;;
    esac
    # shellcheck disable=SC2086
    exec maestro --device "$DEVICE_UDID" test $PASSTHRU
  fi

  case "$SUITE" in
    guest|no-auth)
      echo "Suite guest: excluding authenticated + pro." >&2
      exec maestro --device "$DEVICE_UDID" test --exclude-tags authenticated,pro .maestro/
      ;;
    auth|authenticated)
      require_auth
      echo "Suite auth: --include-tags authenticated" >&2
      exec maestro --device "$DEVICE_UDID" test --include-tags authenticated .maestro/
      ;;
    pro)
      require_pro
      echo "Suite pro: --include-tags pro" >&2
      exec maestro --device "$DEVICE_UDID" test --include-tags pro .maestro/
      ;;
    tags)
      [ -n "$TAGS" ] || { echo "--tags needs a value." >&2; exit 1; }
      case ",$TAGS," in
        *,authenticated,*|*,auth,*) require_auth ;;
      esac
      case ",$TAGS," in
        *,pro,*) require_pro ;;
      esac
      echo "Suite tags: --include-tags $TAGS" >&2
      exec maestro --device "$DEVICE_UDID" test --include-tags "$TAGS" .maestro/
      ;;
    all)
      if [ "$has_auth" -eq 0 ]; then
        echo "No Free auth in .env — excluding authenticated + pro flows." >&2
        exec maestro --device "$DEVICE_UDID" test --exclude-tags authenticated,pro .maestro/
      fi
      if [ "$has_pro" -eq 0 ]; then
        echo "No Pro auth in .env — pro flows will fail until set (see .env.example)." >&2
      fi
      exec maestro --device "$DEVICE_UDID" test .maestro/
      ;;
    *)
      echo "Unknown suite: $SUITE" >&2
      exit 1
      ;;
  esac
}

API_URL="$(resolve_api_url "$ENV_ARG")"
echo "Env: $ENV_ARG → $API_URL" >&2
echo "Suite: $SUITE${TAGS:+ ($TAGS)}" >&2

DEVICE_UDID="$(resolve_device_udid)"
echo "Using simulator $DEVICE_UDID" >&2

if [ "$DO_BUILD" -eq 1 ]; then
  build_app "$API_URL"
  export MAESTRO_EXPECTED_API_URL="$API_URL"
fi

if [ "$SUITE" = "none" ]; then
  echo "Build finished (--build-only)." >&2
  exit 0
fi

run_maestro
