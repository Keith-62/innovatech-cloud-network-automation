import json
import os
import time
import uuid

import boto3
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
ec2 = boto3.client("ec2")
sns = boto3.client("sns")

TABLE_NAME = os.environ["EVENTS_TABLE"]
TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]
NETWORK_ACL_ID = os.environ["NETWORK_ACL_ID"]

BLOCK_RULE_NUMBER = 100


def handler(event, context):
    body = json.loads(event.get("body") or "{}")

    if "suspicious_ip" in body:
        event_type = "suspicious_traffic"
        detail = body.get("reason", "unspecified suspicious pattern")
        should_block = body.get("block", True)
        actions_taken = handle_suspicious_traffic(body["suspicious_ip"], detail, should_block)
    elif "alertname" in body:
        event_type = "metric_alert"
        detail = body["alertname"]
        actions_taken = handle_metric_alert(detail)
    else:
        event_type = "unknown"
        detail = "unrecognized payload"
        actions_taken = ["logged_only"]

    log_event(event_type, detail, actions_taken)

    return {
        "statusCode": 200,
        "body": json.dumps({"event_type": event_type, "actions_taken": actions_taken}),
    }


def handle_metric_alert(detail):
    sns.publish(
        TopicArn=TOPIC_ARN,
        Subject="SOAR: metric alert",
        Message=f"Grafana alert fired: {detail}",
    )
    return ["sns_notification"]


def handle_suspicious_traffic(source_ip, detail, should_block):
    subject = "SOAR: suspicious traffic blocked" if should_block else "SOAR: suspicious traffic detected"
    message = f"Blocked {source_ip}: {detail}" if should_block else f"Detected (not blocked) {source_ip}: {detail}"

    sns.publish(TopicArn=TOPIC_ARN, Subject=subject, Message=message)

    actions_taken = ["sns_notification"]
    if should_block:
        block_ip(source_ip)
        actions_taken.append("network_acl_block")
    return actions_taken


def block_ip(source_ip):
    try:
        ec2.delete_network_acl_entry(
            NetworkAclId=NETWORK_ACL_ID,
            RuleNumber=BLOCK_RULE_NUMBER,
            Egress=False,
        )
    except ClientError:
        pass

    ec2.create_network_acl_entry(
        NetworkAclId=NETWORK_ACL_ID,
        RuleNumber=BLOCK_RULE_NUMBER,
        Protocol="-1",
        RuleAction="deny",
        Egress=False,
        CidrBlock=f"{source_ip}/32",
        PortRange={"From": 0, "To": 65535},
    )


def log_event(event_type, detail, actions_taken):
    dynamodb.Table(TABLE_NAME).put_item(
        Item={
            "event_id": str(uuid.uuid4()),
            "timestamp": str(int(time.time())),
            "event_type": event_type,
            "detail": detail,
            "actions_taken": actions_taken,
        }
    )
