SOAR notes - for me to glance at before/during feedback
(not written up yet, not deployed yet, just notes while building)

===================================================
PIECES I'VE BUILT (terraform written, NOT applied to real AWS yet as of today 11/4)
===================================================

1. DynamoDB table (soar_events)
   - just a log, one row per event: event_id, timestamp, type, detail, what actions got taken
   - PAY_PER_REQUEST billing, not provisioned capacity, bc this is like a handful of events a day not a
     real high traffic table, no reason to pay for capacity sitting idle
   - this is what REQ-09 wants, "SOAR's own status has to be visible on the dashboard" - Grafana reads
     from this table later

2. Lambda IAM role
   - only allowed to: write to that ONE dynamodb table, publish to the ONE sns topic, touch that ONE
     network acl
   - same least-privilege thing I've been doing all semester (CI/CD creds, SSM access etc)
   - describe actions on ec2 can't be scoped to one resource (aws limitation, not my choice) so that
     one has to be "*"

3. the Lambda function itself (soar/lambda_function.py)
   - reads the POST body, checks if it has "suspicious_ip" or "alertname" in it to decide what kind of
     event it is (didn't want to require a separate "type" field both event sources would have to agree on)
   - metric alert -> just sns.publish (email)
   - suspicious traffic -> sns.publish AND block_ip()
   - always logs to dynamo no matter what happened
   - uses boto3 (aws's python sdk), gets its permissions from the IAM role automatically, no keys
     anywhere in the code

4. API Gateway
   - HTTP api (not REST api - cheaper/simpler, all I need is one POST route)
   - one route: POST /soar-event
   - this is literally what Grafana's webhook setting and my future script will point at

===================================================
THE THING I CAUGHT MYSELF ON TODAY (probably gonna get asked about this)
===================================================
- original phase 1 design said the block action = "security group deny rule"
- that's not actually a thing!! security groups are ALLOW ONLY, there's no deny rule in a security group,
  AWS doesn't support it
- the actual aws thing that can deny a specific ip = Network ACL (NACL). stateless, subnet level,
  numbered rules, can do explicit allow AND deny
- so i switched the design to use a NACL instead. caught this myself before building the IAM
  permissions (good thing too bc the permissions needed are totally different - nacl entry actions
  not security group actions)
- ties back to network+ stuff: SG = stateful/allow-only/instance level. NACL = stateless/allow+deny/subnet level

===================================================
THE "ONE BLOCK SLOT" SIMPLIFICATION (also will probably get asked)
===================================================
- the nacl rule number for soar's block is always 100, fixed
- every time it blocks a NEW ip, it first deletes whatever was in slot 100, then creates the new block
- so only ONE ip can be actively blocked at a time, a second attacker would bump the first one out
- why not just add a new rule number every time instead? -> nacls have a hard cap on how many rules
  they can hold (20 by default), an ever growing list would eventually break, also a permanent block
  with no expiry is kind of a bad outcome for a demo system anyway
- honest answer if asked "what happens with two attackers at once": it only handles one. would need
  an actual table of active blocks + expiry logic for that, which is more than this scope needs right now

===================================================
STILL OPEN / IF I GET ASKED AND BLANK ON IT
===================================================
not done yet:
- terraform init/plan/apply not run yet - everything above is written, not deployed
- "unusual protocol" trigger still only defined generally (toon flagged this 10/14), need a real
  definition once the traffic analysis script actually gets built (not started yet)
- hybrid-simulation open question (toon said check with erik) - haven't done that yet
- not wired into CI/CD yet, still need to trigger terraform apply through the self-hosted runner
- reused the SAME sns topic from CS1 phase 3 instead of making a new one - simpler than two channels
- no retry/error handling if the ip it tries to block is invalid or something weird happens

likely questions:
Q: why lambda and not just another ECS container for SOAR?
A: serverless = no container running 24/7 costing money when nothing's happening, and it's naturally on
   a different compute platform than ECS which satisfies REQ-08 for free basically

Q: why dynamodb and not just another table in the existing mysql rds?
A: wanted soar's log to not depend on rds being up (rds gets stopped/started/destroyed a lot this
   semester lol), dynamodb is also just simpler for this, no schema migrations, pay per request

Q: how does soar know it's a grafana alert vs the traffic script?
A: just checks which key is in the json body (alertname vs suspicious_ip), not a separate type field

Q: is this actually deployed and tested right now?
A: no - written, reviewed, not applied. next step is terraform plan/apply then a real test hitting the
   webhook url with a fake payload
