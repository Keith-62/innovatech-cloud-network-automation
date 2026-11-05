import ipaddress
import time

import boto3
import requests

REGION = "eu-central-1"
LOG_GROUP = "/aws/vpc/innovatech-dev-flow-logs"
WEBHOOK_URL = "https://09vpayt4ae.execute-api.eu-central-1.amazonaws.com/soar-event"
LOOKBACK_MINUTES = 15
PORT_SCAN_THRESHOLD = 5

PROTOCOL_NAMES = {1: "ICMP", 6: "TCP", 17: "UDP"}

logs = boto3.client("logs", region_name=REGION)


def run_query(query):
    end_time = int(time.time())
    start_time = end_time - LOOKBACK_MINUTES * 60

    response = logs.start_query(
        logGroupName=LOG_GROUP,
        startTime=start_time,
        endTime=end_time,
        queryString=query,
    )
    query_id = response["queryId"]

    while True:
        result = logs.get_query_results(queryId=query_id)
        if result["status"] in ("Complete", "Failed", "Cancelled"):
            return result["results"]
        time.sleep(1)


def field(row, name):
    for item in row:
        if item["field"] == name:
            return item["value"]
    return None


def is_private(ip):
    try:
        return ipaddress.ip_address(ip).is_private
    except ValueError:
        return False


def detect_unusual_protocol():
    query = """fields srcAddr, protocol
| filter protocol != 6
| stats count(*) as hits by srcAddr, protocol"""

    findings = []
    for row in run_query(query):
        ip = field(row, "srcAddr")
        protocol = int(field(row, "protocol"))
        proto_name = PROTOCOL_NAMES.get(protocol, f"protocol {protocol}")
        findings.append((ip, f"unusual protocol: {proto_name} traffic from {ip}", False))
    return findings


def detect_port_scan():
    query = f"""fields srcAddr, dstPort
| stats count_distinct(dstPort) as portCount by srcAddr
| filter portCount > {PORT_SCAN_THRESHOLD}"""

    findings = []
    for row in run_query(query):
        ip = field(row, "srcAddr")
        port_count = field(row, "portCount")
        findings.append(
            (ip, f"suspicious traffic: {port_count} different ports touched by {ip} in {LOOKBACK_MINUTES} minutes", True)
        )
    return findings


def report_to_soar(ip, reason, block):
    response = requests.post(WEBHOOK_URL, json={"suspicious_ip": ip, "reason": reason, "block": block})
    print(f"reported {ip}: {response.json()}")


def main():
    reported = set()

    # port scans first, so a genuine scan pattern wins the one block slot
    # over an IP that also shows up as a one-off unusual-protocol hit
    for ip, reason, block in detect_port_scan() + detect_unusual_protocol():
        if ip in reported:
            continue
        reported.add(ip)
        if is_private(ip):
            print(f"skipping {ip}, internal address, not a candidate for blocking")
            continue
        print(reason)
        report_to_soar(ip, reason, block)

    if not reported:
        print(f"nothing suspicious found in the last {LOOKBACK_MINUTES} minutes")


if __name__ == "__main__":
    main()
