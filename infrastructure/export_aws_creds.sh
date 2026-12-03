#!/usr/bin/env bash
# Usage:  source ./assume.sh [no_access|executor]   (default role: no_access)
# Undo:   unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_CREDENTIAL_EXPIRATION AWS_ENDPOINT_URL

_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
_tf_dir="$_script_dir/terraform"
_role="${1:-no_access}"

case "$_role" in
  no_access|executor) ;;
  *)
    echo "Usage: source ./assume.sh [no_access|executor]" >&2
    unset _script_dir _tf_dir _role
    return 1 2>/dev/null || exit 1
    ;;
esac

# Drop previous assumed-role creds/endpoint so we start from the base identity
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_CREDENTIAL_EXPIRATION AWS_ENDPOINT_URL

# Empty in prod, emulator URL in dev (from the `endpoint` output)
_endpoint="$(terraform -chdir="$_tf_dir" output -raw endpoint 2>/dev/null)"

_role_arn="$(terraform -chdir="$_tf_dir" output -raw "${_role}_role_arn")" || {
  echo "Could not read ${_role}_role_arn (run terraform apply first?)" >&2
  unset _script_dir _tf_dir _role _endpoint
  return 1 2>/dev/null || exit 1
}

# Dev: ministack forces auth, so the caller must be test/test.
# Prod: _base_env stays empty and your normal credentials are used.
_base_env=()
_ep_args=()
if [ -n "$_endpoint" ]; then
  _base_env=(AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test)
  _ep_args=(--endpoint-url "$_endpoint")
fi

_creds="$(env "${_base_env[@]}" aws "${_ep_args[@]}" sts assume-role \
  --role-arn "$_role_arn" \
  --role-session-name "${_role}-session" \
  --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken,Expiration]' \
  --output text)" || {
  echo "assume-role failed" >&2
  unset _script_dir _tf_dir _role _endpoint _role_arn _base_env _ep_args
  return 1 2>/dev/null || exit 1
}

read -r AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_CREDENTIAL_EXPIRATION <<< "$_creds"
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_CREDENTIAL_EXPIRATION
[ -n "$_endpoint" ] && export AWS_ENDPOINT_URL="$_endpoint"

# Write credentials for the backend, keeping any other variables already in .env
_backend_dir="$_script_dir/../backend"
_env_file="$_backend_dir/.env.dev"
if [ -d "$_backend_dir" ]; then
  _tmp="$(mktemp)"
  [ -f "$_env_file" ] && grep -vE '^(AWS_ACCESS_KEY_ID|AWS_SECRET_ACCESS_KEY|AWS_SESSION_TOKEN|AWS_CREDENTIAL_EXPIRATION|AWS_ENDPOINT_URL)=' "$_env_file" > "$_tmp"
  {
    echo "AWS_ACCESS_KEY_ID=$AWS_ACCESS_KEY_ID"
    echo "AWS_SECRET_ACCESS_KEY=$AWS_SECRET_ACCESS_KEY"
    echo "AWS_SESSION_TOKEN=$AWS_SESSION_TOKEN"
    echo "AWS_CREDENTIAL_EXPIRATION=$AWS_CREDENTIAL_EXPIRATION"
    [ -n "$_endpoint" ] && echo "AWS_ENDPOINT_URL=$_endpoint"
  } >> "$_tmp"
  mv "$_tmp" "$_env_file" && chmod 600 "$_env_file"
  echo "Wrote $_env_file"
else
  echo "Skipped .env: $_backend_dir not found" >&2
fi

echo "Assumed $_role in ${_endpoint:+dev ($_endpoint)}${_endpoint:-prod (real AWS)}, expires $AWS_CREDENTIAL_EXPIRATION"
unset _script_dir _tf_dir _role _endpoint _role_arn _base_env _ep_args _creds _backend_dir _env_file _tmp