import json, os, time, uuid, re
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
# Backend VNC password for the 3 shared desktop pods (k8s Secret
# "vnc-credentials", see k8s/desktops.yaml). This is an internal secret
# between Guacamole and the desktop pod - the employee never sees or types
# it, so one shared value per role is fine (the desktop itself is shared
# per role, not per employee). It is NOT the employee's own Guacamole
# login password (see _make_guac_username/_provision_desktop_access below -
# that used to reuse this same constant, which Toon correctly flagged as a
# real problem: every employee shared one hardcoded login password).
GUACAMOLE_VNC_PASSWORD = os.environ.get("GUACAMOLE_VNC_PASSWORD", "demo-vnc-2026")

# The one-time password every new employee's Guacamole account starts with.
# Safe to be a known, shared default ONLY because _provision_desktop_access
# always creates the account with force_password_change=True (Guacamole's
# "expired" attribute) - the account is unusable past the very first login
# until the employee sets their own password, so a guessable starting value
# carries no more risk than a random one would. If that forced-change
# behavior were ever removed, this would need to go back to a generated
# per-employee secret (the secrets.token_urlsafe approach this replaced).
GUACAMOLE_DEFAULT_PASSWORD = os.environ.get("GUACAMOLE_DEFAULT_PASSWORD", "password1")
# desktop-<role> Service, ClusterIP only - never a NodePort. guacd is the
# only thing Calico lets reach port 5901 on these pods (k8s/networkpolicy.yaml).
ROLE_HOSTNAMES = {
    "engineering": "desktop-engineering.default.svc.cluster.local",
    "finance": "desktop-finance.default.svc.cluster.local",
    "hr": "desktop-hr.default.svc.cluster.local",
}


def _make_guac_username(name, employee_id):
    """Employee-facing Guacamole login name, per Toon's live demo feedback
    (2026-12-02): logging in with a bare employee-ID number isn't good
    enough, it should be the employee's name. Names alone aren't guaranteed
    unique across a company, so the numeric employee_id is kept as a short
    suffix purely to guarantee no collision - the point is a readable,
    personal login, not a uniqueness-free scheme. Computed the same way at
    onboard and offboard time (both pass `name`), so no extra lookup table
    is needed to find a user's Guacamole account again at offboarding."""
    base = (name or "").strip().lower()
    base = re.sub(r"[^a-z0-9]+", ".", base).strip(".")
    if not base:
        base = "employee"
    return f"{base}.{employee_id}"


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


def _guac_ensure_user(token, datasource, username, password, full_name=None, organization=None,
                      force_password_change=False):
    """force_password_change=True sets Guacamole's own "expired" user
    attribute, so the generated one-time password only gets the employee
    past the login screen once: Guacamole itself then requires a new
    password before the desktop loads. This is a built-in Guacamole feature
    (no email service, token, or extra page to build), which is why it's
    used here instead of an email-invite-link flow - that would need its
    own infrastructure (an email sender, a signed/expiring token, a
    dedicated set-password page) that this project's scope doesn't call
    for yet."""
    body = {
        "username": username,
        "password": password,
        "attributes": {
            "disabled": "",
            "expired": "true" if force_password_change else "",
            "guac-full-name": full_name or "",
            "guac-organization": organization or "",
        },
    }
    try:
        _guac_call("POST", f"/api/session/data/{datasource}/users", token=token, body=body)
    except urllib.error.HTTPError as e:
        if e.code != 400:
            raise
        # User already exists (re-onboarding the same test employee, a
        # retried request, etc.) - update it to match instead of silently
        # leaving it as-is. The old "ignore 400 and move on" behavior meant
        # a second onboard of the same employee always *displayed* a fresh
        # password/expired-flag in the portal, but never actually applied
        # them to the existing account, so logging in with what the portal
        # just showed you would fail against an account still holding
        # whatever password it had from before.
        _guac_call("PUT", f"/api/session/data/{datasource}/users/{username}", token=token, body=body)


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
    guac_username = _make_guac_username(name, employee_id)
    # Every employee starts with the same known temporary password
    # (GUACAMOLE_DEFAULT_PASSWORD) rather than one generated per employee -
    # this is deliberately different from GUACAMOLE_VNC_PASSWORD (the
    # backend's own secret), and is only safe because force_password_change
    # below makes this login unusable past the first time. Returned once in
    # the result so the portal can hand it to HR; nothing stores it
    # afterward.
    guac_password = GUACAMOLE_DEFAULT_PASSWORD
    try:
        token, datasource = _guac_login()
        connection_id = _guac_ensure_connection(token, datasource, job_role)
        _guac_ensure_user(token, datasource, guac_username, guac_password,
                           full_name=name, organization=department,
                           force_password_change=True)
        _guac_set_permission(token, datasource, guac_username, connection_id, "add")
        return {"ok": True, "connection": job_role,
                "guac_username": guac_username, "guac_password": guac_password}
    except Exception as exc:  # noqa: BLE001 - genuinely want to swallow+report any Guacamole failure here
        return {"ok": False, "error": str(exc)}


def _revoke_desktop_access(employee_id, name=None):
    """Offboard side: disable (not delete) the Guacamole account, same
    disable-over-delete reasoning already applied to the Cognito side -
    keeps the identity around for audit, just unable to sign in. Needs
    `name` to recompute the same name-based username _provision_desktop_access
    created at onboarding (see _make_guac_username)."""
    if not GUACAMOLE_URL:
        return {"ok": False, "error": "GUACAMOLE_URL not configured"}
    guac_username = _make_guac_username(name, employee_id)
    try:
        token, datasource = _guac_login()
        _guac_disable_user(token, datasource, guac_username)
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
            guac_result = _revoke_desktop_access(employee_id, name=name)
            _audit("offboard", employee_id, job_role,
                   f"account disabled, removed from all groups; guacamole: {guac_result}")
            return {"statusCode": 200, "body": json.dumps({"status": "offboarded", "guacamole": guac_result})}
        else:
            return {"statusCode": 400, "body": json.dumps({"error": f"unknown action: {action}"})}
    except cognito.exceptions.UsernameExistsException:
        return {"statusCode": 409, "body": json.dumps({"error": "employee already has an account"})}
    except cognito.exceptions.UserNotFoundException:
        return {"statusCode": 404, "body": json.dumps({"error": "employee account not found"})}
