import json, os, time, uuid
import urllib.request, urllib.parse, urllib.error

import boto3

cognito = boto3.client("cognito-idp")
dynamodb = boto3.resource("dynamodb")

USER_POOL_ID = os.environ["USER_POOL_ID"]
AUDIT_TABLE_NAME = os.environ["AUDIT_TABLE_NAME"]
ROLE_GROUPS = {"engineering": "engineering", "finance": "finance", "hr": "hr"}

# --- Guacamole wiring (role-based virtual desktop access) ---------------
# GUACAMOLE_URL points at the k3s node's public NodePort (no TLS yet - same
# MVP simplification as the portal frontend, see k3s.tf). Guacamole has no
# admin SDK, only a REST API, so this talks to it with plain urllib instead
# of pulling in a new dependency (stdlib only - nothing to vendor into the
# Lambda zip).
GUACAMOLE_URL = os.environ.get("GUACAMOLE_URL", "")
GUACAMOLE_ADMIN_USER = os.environ.get("GUACAMOLE_ADMIN_USER", "guacadmin")
GUACAMOLE_ADMIN_PASSWORD = os.environ.get("GUACAMOLE_ADMIN_PASSWORD", "")
# Shared VNC password for all 3 desktop pods (k8s Secret "vnc-credentials",
# see k8s/desktops.yaml). A single shared demo credential, not per-employee -
# documented MVP simplification, same spirit as the no-TLS NodePort above.
GUACAMOLE_VNC_PASSWORD = os.environ.get("GUACAMOLE_VNC_PASSWORD", "demo-vnc-2026")
# desktop-<role> Service, ClusterIP only - never a NodePort. guacd is the
# only thing Calico lets reach port 5901 on these pods (k8s/networkpolicy.yaml).
ROLE_HOSTNAMES = {
    "engineering": "desktop-engineering.default.svc.cluster.local",
    "finance": "desktop-finance.default.svc.cluster.local",
    "hr": "desktop-hr.default.svc.cluster.local",
}


def _audit(event_type, employee_id, job_role, detail):
    table = dynamodb.Table(AUDIT_TABLE_NAME)
    table.put_item(Item={"event_id": str(uuid.uuid4()), "timestamp": int(time.time()),
        "event_type": event_type, "employee_id": employee_id, "job_role": job_role or "", "detail": detail})


def _guac_call(method, path, token=None, body=None, form=None):
    url = f"{GUACAMOLE_URL}{path}"
    if token:
        sep = "&" if "?" in url else "?"
        url = f"{url}{sep}token={urllib.parse.quote(token)}"

    data = None
    headers = {}
    if form is not None:
        data = urllib.parse.urlencode(form).encode()
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    elif body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"

    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=8) as resp:
        raw = resp.read()
        return json.loads(raw) if raw else {}


def _guac_login():
    result = _guac_call("POST", "/api/tokens", form={
        "username": GUACAMOLE_ADMIN_USER, "password": GUACAMOLE_ADMIN_PASSWORD})
    return result["authToken"], result["dataSource"]


def _guac_ensure_connection(token, datasource, job_role):
    """Finds the pre-agreed per-role connection, creating it on first use
    so there is no manual one-time Guacamole setup step to forget under
    time pressure. Returns the connection's identifier."""
    conns = _guac_call("GET", f"/api/session/data/{datasource}/connections", token=token)
    for conn_id, conn in conns.items():
        if conn.get("name") == job_role:
            return conn_id

    created = _guac_call("POST", f"/api/session/data/{datasource}/connections", token=token, body={
        "parentIdentifier": "ROOT",
        "name": job_role,
        "protocol": "vnc",
        "parameters": {
            "hostname": ROLE_HOSTNAMES[job_role],
            "port": "5901",
            "password": GUACAMOLE_VNC_PASSWORD,
        },
        "attributes": {},
    })
    return created["identifier"]


def _guac_ensure_user(token, datasource, username, password, full_name=None, organization=None):
    try:
        _guac_call("POST", f"/api/session/data/{datasource}/users", token=token, body={
            "username": username,
            "password": password,
            "attributes": {
                "disabled": "",
                "guac-full-name": full_name or "",
                "guac-organization": organization or "",
            },
        })
    except urllib.error.HTTPError as e:
        if e.code != 400:  # 400 here means "user already exists" - fine, idempotent
            raise


def _guac_set_permission(token, datasource, username, connection_id, op):
    _guac_call("PATCH", f"/api/session/data/{datasource}/users/{username}/permissions", token=token, body=[
        {"op": op, "path": f"/connectionPermissions/{connection_id}", "value": "READ"}
    ])


def _guac_disable_user(token, datasource, username):
    _guac_call("PUT", f"/api/session/data/{datasource}/users/{username}", token=token, body={
        "username": username,
        "attributes": {"disabled": "true"},
    })


def _provision_desktop_access(employee_id, job_role, name=None, department=None):
    """Onboard side of the Guacamole integration. Never raises - a Guacamole
    outage must not block the Cognito account from being created; failures
    are reported back in the response/audit detail instead."""
    if not GUACAMOLE_URL:
        return {"ok": False, "error": "GUACAMOLE_URL not configured"}
    try:
        token, datasource = _guac_login()
        connection_id = _guac_ensure_connection(token, datasource, job_role)
        _guac_ensure_user(token, datasource, employee_id, GUACAMOLE_VNC_PASSWORD,
                           full_name=name, organization=department)
        _guac_set_permission(token, datasource, employee_id, connection_id, "add")
        return {"ok": True, "connection": job_role}
    except Exception as exc:  # noqa: BLE001 - genuinely want to swallow+report any Guacamole failure here
        return {"ok": False, "error": str(exc)}


def _revoke_desktop_access(employee_id):
    """Offboard side: disable (not delete) the Guacamole account, same
    disable-over-delete reasoning already applied to the Cognito side -
    keeps the identity around for audit, just unable to sign in."""
    if not GUACAMOLE_URL:
        return {"ok": False, "error": "GUACAMOLE_URL not configured"}
    try:
        token, datasource = _guac_login()
        _guac_disable_user(token, datasource, employee_id)
        return {"ok": True}
    except Exception as exc:  # noqa: BLE001
        return {"ok": False, "error": str(exc)}


def handler(event, context):
    body = json.loads(event.get("body") or "{}")
    action = body.get("action"); employee_id = body.get("employee_id"); job_role = body.get("job_role")
    name = body.get("name"); department = body.get("department")
    if not action or not employee_id:
        return {"statusCode": 400, "body": json.dumps({"error": "action and employee_id are required"})}
    try:
        if action == "onboard":
            group = ROLE_GROUPS.get(job_role)
            if not group:
                return {"statusCode": 400, "body": json.dumps({"error": f"unknown job_role: {job_role}"})}
            temp_password = "Tmp-" + str(uuid.uuid4())[:12] + "1!"
            cognito.admin_create_user(UserPoolId=USER_POOL_ID, Username=employee_id,
                TemporaryPassword=temp_password, MessageAction="SUPPRESS")
            cognito.admin_add_user_to_group(UserPoolId=USER_POOL_ID, Username=employee_id, GroupName=group)
            guac_result = _provision_desktop_access(employee_id, job_role, name=name, department=department)
            _audit("onboard", employee_id, job_role,
                   f"account created, added to group '{group}'; guacamole: {guac_result}")
            return {"statusCode": 200, "body": json.dumps({"status": "onboarded", "group": group, "guacamole": guac_result})}
        elif action == "offboard":
            groups = cognito.admin_list_groups_for_user(UserPoolId=USER_POOL_ID, Username=employee_id)
            for g in groups.get("Groups", []):
                cognito.admin_remove_user_from_group(UserPoolId=USER_POOL_ID, Username=employee_id, GroupName=g["GroupName"])
            cognito.admin_disable_user(UserPoolId=USER_POOL_ID, Username=employee_id)
            guac_result = _revoke_desktop_access(employee_id)
            _audit("offboard", employee_id, job_role,
                   f"account disabled, removed from all groups; guacamole: {guac_result}")
            return {"statusCode": 200, "body": json.dumps({"status": "offboarded", "guacamole": guac_result})}
        else:
            return {"statusCode": 400, "body": json.dumps({"error": f"unknown action: {action}"})}
    except cognito.exceptions.UsernameExistsException:
        return {"statusCode": 409, "body": json.dumps({"error": "employee already has an account"})}
    except cognito.exceptions.UserNotFoundException:
        return {"statusCode": 404, "body": json.dumps({"error": "employee account not found"})}
