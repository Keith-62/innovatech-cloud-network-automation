import json
import os
import time
import uuid

import boto3

cognito = boto3.client("cognito-idp")
dynamodb = boto3.resource("dynamodb")

USER_POOL_ID = os.environ["USER_POOL_ID"]
AUDIT_TABLE_NAME = os.environ["AUDIT_TABLE_NAME"]

# Static role -> Cognito group mapping. MVP: a fixed table in code, not a
# separate service, same reasoning already used for Narrekappe's
# vulnerable-machine catalog file (REQ-10).
ROLE_GROUPS = {
    "engineering": "engineering",
    "finance": "finance",
    "hr": "hr",
}


def _audit(event_type, employee_id, job_role, detail):
    table = dynamodb.Table(AUDIT_TABLE_NAME)
    table.put_item(
        Item={
            "event_id": str(uuid.uuid4()),
            "timestamp": int(time.time()),
            "event_type": event_type,
            "employee_id": employee_id,
            "job_role": job_role or "",
            "detail": detail,
        }
    )


def handler(event, context):
    body = json.loads(event.get("body") or "{}")
    action = body.get("action")
    employee_id = body.get("employee_id")
    job_role = body.get("job_role")

    if not action or not employee_id:
        return {
            "statusCode": 400,
            "body": json.dumps({"error": "action and employee_id are required"}),
        }

    try:
        if action == "onboard":
            group = ROLE_GROUPS.get(job_role)
            if not group:
                return {
                    "statusCode": 400,
                    "body": json.dumps({"error": f"unknown job_role: {job_role}"}),
                }

            temp_password = "Tmp-" + str(uuid.uuid4())[:12] + "1!"
            cognito.admin_create_user(
                UserPoolId=USER_POOL_ID,
                Username=employee_id,
                TemporaryPassword=temp_password,
                MessageAction="SUPPRESS",
            )
            cognito.admin_add_user_to_group(
                UserPoolId=USER_POOL_ID,
                Username=employee_id,
                GroupName=group,
            )
            _audit("onboard", employee_id, job_role, f"account created, added to group '{group}'")
            return {
                "statusCode": 200,
                "body": json.dumps({"status": "onboarded", "group": group}),
            }

        elif action == "offboard":
            # Remove every group membership first, then disable the account.
            # Disable, not delete: Toon's 2026-11-30 feedback (keep the account
            # for a retention window in case of an HR mistake or an internal
            # investigation; actual deletion is a documented next step, not
            # built in this MVP pass).
            groups = cognito.admin_list_groups_for_user(
                UserPoolId=USER_POOL_ID, Username=employee_id
            )
            for g in groups.get("Groups", []):
                cognito.admin_remove_user_from_group(
                    UserPoolId=USER_POOL_ID,
                    Username=employee_id,
                    GroupName=g["GroupName"],
                )
            cognito.admin_disable_user(UserPoolId=USER_POOL_ID, Username=employee_id)
            _audit("offboard", employee_id, job_role, "account disabled, removed from all groups")
            return {"statusCode": 200, "body": json.dumps({"status": "offboarded"})}

        else:
            return {
                "statusCode": 400,
                "body": json.dumps({"error": f"unknown action: {action}"}),
            }

    except cognito.exceptions.UsernameExistsException:
        return {"statusCode": 409, "body": json.dumps({"error": "employee already has an account"})}
    except cognito.exceptions.UserNotFoundException:
        return {"statusCode": 404, "body": json.dumps({"error": "employee account not found"})}
