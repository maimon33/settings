#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/kube-utils-test.XXXXXX")"
TEST_LOG="$TEST_DIR/kubectl.log"
trap 'rm -rf "$TEST_DIR"' EXIT

# shellcheck source=../shell/kubernetes.sh
. "$REPO_DIR/shell/kubernetes.sh"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
assert_log() { grep -F -- "$1" "$TEST_LOG" >/dev/null || fail "missing kubectl call: $1"; }
reset_log() { : >"$TEST_LOG"; }

kubectl() {
  printf '%s\n' "$*" >>"$TEST_LOG"
  case "$*" in
    'config current-context') printf 'test-cluster\n' ;;
    'config view --minify -o jsonpath={..namespace}') printf 'test-ns' ;;
    'config get-contexts test-cluster -o name') printf 'test-cluster\n' ;;
    'config get-contexts old -o name') printf 'old\n' ;;
    'config get-contexts spare -o name') printf 'spare\n' ;;
    'config get-contexts old') printf 'CURRENT NAME CLUSTER AUTHINFO NAMESPACE\n old old-cluster old-user default\n' ;;
    'config get-contexts spare') printf 'CURRENT NAME CLUSTER AUTHINFO NAMESPACE\n spare spare-cluster spare-user default\n' ;;
    'config get-clusters') printf 'NAME\ncluster-a\n' ;;
    'config get-users') printf 'NAME\nuser-a\n' ;;
    '--context test-cluster config view --minify --flatten --raw') printf 'apiVersion: v1\ncurrent-context: test-cluster\n' ;;
    '--context test-cluster get namespace dev') return 0 ;;
    'get namespace target') return 0 ;;
    'get deployment/api -o jsonpath={.spec.replicas}') printf '3' ;;
    get\ pods\ -n\ test-ns\ -l\ app=api*) printf 'api-abc\ttrue \n' ;;
    'get service api -o json')
      printf '%s\n' '{"apiVersion":"v1","kind":"Service","metadata":{"name":"api","namespace":"source","uid":"old","resourceVersion":"7","managedFields":[{}]},"spec":{"clusterIP":"10.0.0.1","clusterIPs":["10.0.0.1"],"ports":[{"port":80,"nodePort":30080}]},"status":{"loadBalancer":{}}}'
      ;;
    apply\ --dry-run=server*) return 0 ;;
    diff*) return 1 ;;
    apply\ -f*)
      local manifest="${3:-}"
      jq -e '.metadata.namespace == "target" and .metadata.name == "copy" and
             (.metadata.uid | not) and (.metadata.resourceVersion | not) and
             (.metadata.managedFields | not) and (.status | not) and
             (.spec.clusterIP | not) and (.spec.ports[0].nodePort | not)' "$manifest" >/dev/null
      ;;
    'config view --flatten --raw')
      printf 'flatten-kubeconfig=%s\n' "${KUBECONFIG:-}" >>"$TEST_LOG"
      printf 'apiVersion: v1\nkind: Config\ncurrent-context: qa\n'
      ;;
    --kubeconfig=*)
      case "$*" in
        *' config get-contexts -o name') printf 'qa\n' ;;
        *' config current-context') printf 'qa\n' ;;
        *' config view') return 0 ;;
      esac
      ;;
  esac
}

[ "$(type -t k)" = function ] || fail 'k is not a dispatcher function'
[ "$(alias kc)" = "alias kc='kubectl'" ] || fail 'kc is not the direct kubectl alias'

reset_log
k pods -A >/dev/null
assert_log 'get pods -A'

reset_log
k svc api >/dev/null
assert_log 'get services api'

reset_log
k get configmaps >/dev/null
assert_log 'get configmaps'

reset_log
kbash app=api >/dev/null
assert_log 'get pods -n test-ns -l app=api --field-selector=status.phase=Running'
assert_log 'exec -it pod/api-abc -- sh -c'

reset_log
context_file="$TEST_DIR/context.yaml"
kctx export "$context_file" >/dev/null
assert_log '--context test-cluster config view --minify --flatten --raw'
[ "$(stat -f '%Lp' "$context_file")" = 600 ] || fail 'context export is not mode 600'
grep -F 'current-context: test-cluster' "$context_file" >/dev/null || fail 'context export content missing'

reset_log
if kctx export "$context_file" >/dev/null 2>&1; then fail 'context export overwrote an existing file'; fi
if grep -F 'config view --minify --flatten --raw' "$TEST_LOG" >/dev/null; then fail 'overwrite reached context export'; fi

reset_log
KUBE_AUTO_APPROVE=1 kctx rename old renamed >/dev/null
assert_log 'config rename-context old renamed'

reset_log
KUBE_AUTO_APPROVE=1 kctx delete spare >/dev/null
assert_log 'config delete-context spare'

reset_log
if KUBE_AUTO_APPROVE=1 kctx delete test-cluster >/dev/null 2>&1; then fail 'current context deletion succeeded'; fi
if grep -F 'config delete-context test-cluster' "$TEST_LOG" >/dev/null; then fail 'current context deletion reached kubectl'; fi

reset_log
KUBE_AUTO_APPROVE=1 kctx namespace dev >/dev/null
assert_log '--context test-cluster get namespace dev'
assert_log 'config set-context test-cluster --namespace=dev'

reset_log
KUBE_AUTO_APPROVE=1 kctx create created cluster-a user-a dev >/dev/null
assert_log 'config set-context created --cluster=cluster-a --user=user-a --namespace=dev'

reset_log
if kctx --import >/dev/null 2>"$TEST_DIR/usage.err"; then fail 'import without a file succeeded'; fi
grep -F 'kctx --import FILE' "$TEST_DIR/usage.err" >/dev/null || fail 'import usage missing'
if grep -F 'config view' "$TEST_LOG" >/dev/null; then fail 'import without a file called kubectl'; fi

reset_log
if kctx --import "$TEST_DIR/missing.config" >/dev/null 2>"$TEST_DIR/usage.err"; then fail 'import of missing file succeeded'; fi
grep -F 'file not found' "$TEST_DIR/usage.err" >/dev/null || fail 'missing-file error missing'
grep -F 'kctx --import FILE' "$TEST_DIR/usage.err" >/dev/null || fail 'missing file did not print usage'

reset_log
if kctx --not-a-command >/dev/null 2>"$TEST_DIR/usage.err"; then fail 'unknown option succeeded'; fi
grep -F 'kctx --import FILE' "$TEST_DIR/usage.err" >/dev/null || fail 'unknown option did not print usage'

reset_log
import_src="$TEST_DIR/qa.config"
import_dest="$TEST_DIR/kubeconfig"
printf 'apiVersion: v1\nkind: Config\ncurrent-context: qa\n' >"$import_src"
printf 'apiVersion: v1\nkind: Config\ncurrent-context: prod\n' >"$import_dest"
import_before="$(cat "$import_dest")"
if printf 'no\n' | KUBECONFIG="$import_dest" kctx --import "$import_src" >/dev/null 2>&1; then
  fail 'cancelled import succeeded'
fi
if grep -F 'config view --flatten --raw' "$TEST_LOG" >/dev/null; then fail 'cancelled import reached flatten'; fi
[ "$(cat "$import_dest")" = "$import_before" ] || fail 'cancelled import changed kubeconfig'

reset_log
KUBECONFIG="$import_dest" KUBE_AUTO_APPROVE=1 kctx --import "$import_src" >/dev/null
import_canon="$(cd -- "$TEST_DIR" && pwd)"
assert_log "flatten-kubeconfig=$import_canon/qa.config:$import_canon/kubeconfig"
assert_log 'config use-context qa'
[ "$(stat -f '%Lp' "$import_dest")" = 600 ] || fail 'imported kubeconfig is not mode 600'
grep -F 'current-context: qa' "$import_dest" >/dev/null || fail 'import did not write merged kubeconfig'

kctx help | grep -F 'kctx --import FILE' >/dev/null || fail 'kctx help missing import'

reset_log
KUBE_AUTO_APPROVE=1 kscale deployment/api 3 >/dev/null
assert_log 'scale deployment/api --replicas=3'
assert_log 'rollout status deployment/api'

reset_log
KUBE_AUTO_APPROVE=1 kscale deployment/api +1 >/dev/null
assert_log 'get deployment/api -o jsonpath={.spec.replicas}'
assert_log 'scale deployment/api --current-replicas=3 --replicas=4'
assert_log 'rollout status deployment/api'

reset_log
KUBE_AUTO_APPROVE=1 kscale deployment/api -2 >/dev/null
assert_log 'scale deployment/api --current-replicas=3 --replicas=1'

reset_log
if KUBE_AUTO_APPROVE=1 kscale deployment/api -4 >/dev/null 2>&1; then fail 'scale below zero succeeded'; fi
if grep -F -- 'scale deployment/api' "$TEST_LOG" >/dev/null; then fail 'scale below zero reached kubectl scale'; fi

reset_log
kpf service/api 8080:80 >/dev/null
assert_log 'port-forward --address=127.0.0.1 service/api 8080:80'

reset_log
KUBE_AUTO_APPROVE=1 ksetimage deployment/api api=registry.example/api:v2 >/dev/null
assert_log 'set image deployment/api api=registry.example/api:v2'
if grep -F -- '--record' "$TEST_LOG" >/dev/null; then fail 'obsolete --record flag used'; fi

reset_log
KUBE_AUTO_APPROVE=1 kclone service api target copy >/dev/null
assert_log 'get service api -o json'
assert_log 'apply --dry-run=server -f'

reset_log
if printf 'no\n' | kdelete pod danger >/dev/null 2>&1; then fail 'cancelled delete succeeded'; fi
if grep -F -- 'delete pod danger' "$TEST_LOG" >/dev/null; then fail 'cancelled delete reached kubectl'; fi

printf 'PASS: kubernetes shell toolkit\n'
