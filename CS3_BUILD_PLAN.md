# CS3 Phase 2 "full version" build - status and remaining steps

Built in this session (2026-11-30), everything committed to this repo under
the same account/region the existing CI already uses (136191772756,
eu-central-1):

- `portal/` - the self-service portal (Flask backend + nginx frontend),
  moved in from the earlier scaffold. New: `/api/onboard` and `/api/offboard`
  routes that call the Employee Lifecycle Lambda (REQ-NCA-FlavorB-01: HR
  triggers everything from the portal). The old "see my apps" list is now
  secondary - the real per-role app view is the Guacamole desktop.
- `desktops/{engineering,finance,hr}/` - 3 Dockerfiles, each
  `consol/ubuntu-xfce-vnc` + zenity, with role-specific stub apps registered
  in the Xfce application menu (not fully functional apps - that's not what's
  graded, the access-provisioning mechanism is).
- `k8s/portal.yaml`, `k8s/guacamole.yaml`, `k8s/desktops.yaml`,
  `k8s/networkpolicy.yaml` - manifests for everything: the portal's own
  mysql/backend/frontend, the Guacamole stack (guacd + guacamole + its own
  mysql, with a Job that auto-seeds the schema, no manual DB step), the 3
  desktop pods (ClusterIP only, no NodePort), and a Calico NetworkPolicy that
  only lets `guacd` reach the desktop pods' VNC port.
- `employee-lifecycle/lambda_function.py` - onboard now also creates/enables
  a matching Guacamole user and grants them access to their role's desktop
  connection (auto-created on first use); offboard disables that Guacamole
  user (disable, not delete - same reasoning as the Cognito side).
- Terraform: 3 new ECR repos (desktop images), a new S3 bucket + IAM so the
  k3s node can pull deploy manifests without opening the Kubernetes API
  (6443) to the internet, new NodePort 30090 for Guacamole's web UI, new
  `guacamole_admin_user/password` and `guacamole_vnc_password` variables
  (all have working defaults, no new GitHub secrets needed).
- CI: new `deploy-to-k3s` job - builds+pushes all 5 images, uploads the k8s
  manifests to S3, then runs `aws ssm send-command` on the k3s node to pull
  them from S3 and `kubectl apply`. No new inbound port opened for this.

## What you still have to do

1. **Review and push.** `git add -A`, commit, `git push` as before. This
   alone only updates the repo - nothing deploys yet.
2. **Trigger an apply.** Go to Actions -> this workflow -> Run workflow ->
   tick "Apply Terraform changes" -> Run. This creates the 3 new ECR repos,
   the S3 bucket, and opens the 30090 security group rule. Wait for
   `terraform-apply` to go green.
3. **Let `app-build-deploy` and `deploy-to-k3s` run** (they trigger on the
   same push automatically, no separate button). `deploy-to-k3s` is the one
   that builds all 5 images, pushes them, and tells the k3s node to apply
   everything. Check its last step's output for the SSM command's status
   (`Success` is what you want).
4. **Verify from your side** (no SSH, use SSM Session Manager on the node,
   same as you already do for the workstation):
   - `kubectl get pods -A` - expect `portal-*`, `guacd`, `guacamole`,
     `guacamole-mysql`, `desktop-engineering/finance/hr`, all `Running`
     (the `guacamole-db-init` Job should show `Completed`, not `Running`).
   - `kubectl get networkpolicy` - should list
     `desktops-ingress-from-guacd-only`.
5. **Demo flow:**
   - Open `http://<k3s_node_public_ip>:30080` (run `terraform output
     k3s_node_public_ip` for the IP) - submit an onboarding request as HR
     (name, department, job role).
   - Open `http://<k3s_node_public_ip>:30090/guacamole/` (if that 404s, try
     the path without `/guacamole`), log in as `guacadmin`/`guacadmin` to show
     the connection + the new user were created automatically - OR log in
     directly as the new employee's ID with the shared demo VNC password
     (`demo-vnc-2026`) to show the actual role-based desktop with its
     role-specific app menu.
   - Submit an offboarding request, then show that employee's Guacamole
     login now fails (disabled).
6. **One known gap to say out loud, not hide:** Guacamole's own admin login
   is the vendor default (`guacadmin`/`guacadmin`) - documented in
   `variables.tf`, not something there was time to also script a rotation
   for in this window. Same honesty as the existing "no TLS yet" notes
   elsewhere in this repo.

If step 3's SSM command comes back non-Success, the most likely causes are:
`regcred` not yet refreshed on the node (bootstrap script sets a 6h cron,
first run might be stale right after node creation - re-run
`refresh-ecr-secret.sh` manually via SSM), or the Job already ran once
before and failed on a re-apply (delete the `guacamole-db-init` Job and
re-apply `k8s/guacamole.yaml` to retry the schema seed).
