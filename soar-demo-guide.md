SOAR demo walkthrough - for feedback session
(this is a step-by-step script, follow it in order, actually run the commands
when it says DO, don't just describe what they'd do)

Have open before you start: this file, a PowerShell terminal in the terraform
folder, soar/lambda_function.py, soar.tf, traffic-analysis/traffic_analysis.py,
and a browser tab on the AWS console (DynamoDB, VPC Network ACLs).

Webhook URL: https://09vpayt4ae.execute-api.eu-central-1.amazonaws.com/soar-event

===================================================
STEP 1 - what this is (30 seconds, don't over-explain unless asked)
===================================================
SAY:
"This is CS2 Phase 2, the SOAR half. The other half, Monitoring Expansion,
isn't built yet. Two things are supposed to send an event to one webhook URL:
Grafana for metric alerts, and a Traffic Analysis script that reads VPC Flow
Logs. Grafana itself isn't deployed yet, so today I'll trigger both event
types by hand from PowerShell, to prove the Lambda side works regardless of
who's actually sending the request."

Then name the four pieces, all actually deployed in AWS right now, not just
written:
- API Gateway (HTTP api, one route: POST /soar-event) - the webhook URL itself
- Lambda (soar-rule-engine) - reads the event, decides what kind it is, acts
- DynamoDB (soar-events table) - logs every event, no matter what happened
- SNS - sends an email notification (reusing the same topic from CS1 phase 3,
  didn't want a second separate notification channel for this)
- a Network ACL on the public subnets - this is what actually blocks an IP

===================================================
STEP 2 - bring up the design catch yourself, don't wait to be asked
===================================================
SAY:
"The original Phase 1 design said the block action would be a security group
deny rule. That's not actually something AWS supports, security groups are
allow-only, there's no deny rule on a security group. The real AWS tool for
explicitly denying a specific IP is a Network ACL instead: stateless, subnet
level, numbered rules, can do explicit allow AND deny. I caught this before
building the IAM permissions, which mattered because the permissions needed
ended up completely different, NACL entry actions instead of security group
actions."

If it helps to tie it back to Network+: SG = stateful, allow-only, instance
level. NACL = stateless, allow+deny, subnet level.

===================================================
STEP 3 - show the flow and the code
===================================================
SAY, while pointing at the terminal/architecture (no screen needed, just say it):
"POST from my terminal hits API Gateway, which proxies straight to Lambda.
Lambda checks which key is in the JSON body, alertname or suspicious_ip, and
picks a branch based on that. Every branch logs to DynamoDB no matter what.
Some branches also call SNS for email and/or the NACL for a block. An
alertname event is SNS only. A suspicious_ip event is SNS plus a NACL block,
but only if the sender says block: true. Neither key means it's just logged
and nothing else happens. The IAM role attached to the Lambda, not my own AWS
login, is what's actually allowed to call SNS, touch the NACL, and write to
DynamoDB, scoped to exactly those three things, nothing broader."

DO: have these open and point at them as you say the matching line above:
1. soar/lambda_function.py, the handler() function (top of file) - point at
   the if/elif/else, this is literally "how it decides what kind of event it is"
2. soar/lambda_function.py, the block_ip() function - point at
   delete_network_acl_entry then create_network_acl_entry, this is the
   "one block slot" thing, flag it out loud now, explained fully in step 6
3. soar.tf, the aws_iam_role_policy "soar_lambda_actions" block - four
   statements: WriteEventLog, NotifyViaSns, ManageSoarBlockRule,
   DescribeNetworkAcls. Point out DescribeNetworkAcls is the only one with
   Resource = "*", and say why: AWS doesn't support scoping that specific
   action to one resource, everything else is scoped to one exact
   table/topic/ACL.
4. traffic-analysis/traffic_analysis.py, is_private() and the block field -
   say "this is the part that's actually interesting to walk through, I
   tested this against real traffic, not just a staged payload, and it
   caught two real problems in my own design" (full story in step 7)

===================================================
STEP 4 - LIVE TEST 1: metric alert (notify only)
===================================================
DO, in PowerShell, inside the terraform folder (one line, semicolon-joined so
it still works even if pasted as a single line):

$body = @{ alertname = "test-cpu-alert" } | ConvertTo-Json; Invoke-RestMethod -Uri "https://09vpayt4ae.execute-api.eu-central-1.amazonaws.com/soar-event" -Method Post -Body $body -ContentType "application/json"

What should happen, and what to point at:
- terminal prints back event_type: metric_alert, actions_taken: {sns_notification}
- an email shows up within a few seconds ("Grafana alert fired: test-cpu-alert")
- a new row shows up in the soar-events DynamoDB table - show it live:
  DynamoDB console -> Tables -> innovatech-dev-soar-events -> Explore table
  items -> Run

Gotcha to mention if asked, or if the Item count number comes up: don't trust
the "Item count" number on the table's main Settings page, that's a cached
stat AWS only recalculates roughly every 6 hours, not a live read. Use
"Explore table items" or "Get live item count" instead. ("I actually got
tripped up by this myself the first time I ran this test.")

===================================================
STEP 5 - LIVE TEST 2: suspicious traffic (notify + block)
===================================================
DO:

$body = @{ suspicious_ip = "203.0.113.50"; reason = "test block" } | ConvertTo-Json; Invoke-RestMethod -Uri "https://09vpayt4ae.execute-api.eu-central-1.amazonaws.com/soar-event" -Method Post -Body $body -ContentType "application/json"

(203.0.113.50 is in the TEST-NET-3 reserved range, safe to use as a fake
attacker IP, it never routes anywhere real)

What should happen, and what to point at:
- terminal prints: event_type: suspicious_traffic, actions_taken:
  {sns_notification, network_acl_block}
- email: "Blocked 203.0.113.50: test block"
- the actual block, live: VPC console -> Network ACLs ->
  innovatech-dev-public-nacl -> Inbound rules -> rule 100 should show Deny,
  All traffic, 203.0.113.50/32, sitting above rule 200 (the allow-everything
  baseline)

Can rerun this one as many times as needed, same IP or a different one, rule
100 just gets deleted and recreated each time. Why, is step 6.

===================================================
STEP 6 - explain the one-block-slot simplification
===================================================
SAY:
"Rule 100 is always SOAR's one block slot. Every new block deletes whatever
was there first, then creates the new one, so only one IP can be actively
blocked at a time. I didn't just add a new rule every time instead because
NACLs cap at 20 rules by default, so a list that only ever grows would
eventually break, and a permanent block with no expiry isn't a great outcome
for a demo system either. Honest answer if asked what happens with two
attackers at once: it only handles one, the second block just bumps the
first one out. An actual table of active blocks plus expiry logic would fix
that, more than this scope needs right now."

===================================================
STEP 7 - be upfront about what's still open, don't hide it
===================================================
SAY:
"The Traffic Analysis script is built, deployed, and I tested it live
against real flow-log traffic, not just a staged payload. That live test is
what actually caught two real design flaws, not staged ones: every finding
was escalating to a full block regardless of severity, and one flagged
'attacker' turned out to be my own internal VPC traffic. Both fixed and
reverified the same day. Testing against real traffic instead of a single
staged payload is what caught both, a script that only ever gets tested
against the exact input it was designed for looks correct right up until
something unanticipated shows up, which it always eventually does on
anything actually facing the internet. It also picked up real background
internet scanning hitting my public subnet, which is normal for any public
AWS resource, and that's genuinely useful evidence that the detector works
against real traffic, not just my own test input."

Then list the rest, plainly, no hiding:
- the script has no memory between runs: if the same source IP is still
  active the next time I run it, it gets reported, and emailed, again,
  there's no cooldown/de-dup. Fixing this would need a small persistence
  layer (e.g. a DynamoDB entry per reported IP with a TTL), more than this
  scope needs right now, same reasoning as the one-block-slot call.
- Grafana itself isn't deployed yet, so the metric-alert path is still only
  triggered by hand, not a real alert firing on its own
- workstation.tf on disk still uses the old AMI lookup, needs fixing before
  the next apply touches that instance
- ECS desired_count drift: live is 0, code still says 2, haven't decided yet
  whether to update the variable or just document it as a deliberate manual
  override
- not wired into CI/CD yet
- no retry/error handling if the IP it tries to block turns out to be invalid

===================================================
STEP 8 - ask my own questions, don't just wait for "how'd I do"
===================================================
SAY, pick whichever of these haven't already come up naturally:
1. "Is the one-block-slot simplification defensible scope for this phase, or
   should I build real expiry/multi-block logic before the next check-in?"
2. "Is reusing the CS1 SNS topic fine, or did you want a separate
   notification channel per phase?"
3. "Does 'Orienting' match your own read of where this sits on the scale?"

===================================================
APPENDIX - LIKELY QUESTIONS (reference only, not part of the walkthrough)
===================================================
Q: why Lambda and not another ECS container?
A: serverless, nothing runs (or costs money) when idle, and it's naturally a
   different compute platform than ECS, which is what the requirement
   actually asked for.

Q: why DynamoDB and not the existing MySQL RDS?
A: didn't want SOAR's log depending on RDS being up, RDS gets
   stopped/started/destroyed a lot this semester for cost reasons. also
   simpler, no schema migrations.

Q: how does it know which kind of event it got?
A: just checks which key is present in the JSON body, alertname vs
   suspicious_ip, didn't want to require a separate "type" field both event
   sources would have to agree on.

Q: is this actually deployed and tested, or just written?
A: deployed, and both paths tested live today, not just a clean terraform
   apply. Evidence screenshots in the evidence folder next to this file.

Q: how do you know it actually works against real traffic, not just your
   test payloads?
A: ran the Traffic Analysis script against live flow logs and it picked up
   real background internet scanning hitting my public subnet, not just the
   port-scan pattern I deliberately generated. That's also how I found the
   two bugs in step 7.

Q: what happens if the same suspicious IP shows up on two different runs?
A: it gets reported, and emailed, again, there's no cooldown. Honest known
   gap, not something I'm pretending isn't there, see step 7.
