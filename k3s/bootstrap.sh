#!/bin/bash
set -euxo pipefail

# Single-node k3s server: Flannel disabled and its default NetworkPolicy
# controller disabled too, since Calico (installed below) does both the CNI
# and the actual NetworkPolicy enforcement job instead (REQ-06). Flannel would
# accept NetworkPolicy objects without complaint but silently not enforce them
# - see the CS3 design doc's Calico vs Flannel comparison for the sourced
# reasoning.
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="server --flannel-backend=none --disable-network-policy --write-kubeconfig-mode=644" sh -

export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
until /usr/local/bin/kubectl get nodes >/dev/null 2>&1; do sleep 5; done

# Calico CNI, pinned version (not "latest") so this is reproducible.
/usr/local/bin/kubectl apply -f https://raw.githubusercontent.com/projectcalico/calico/v3.28.0/manifests/calico.yaml

# AWS CLI v2 - not preinstalled on this AMI, needed for the ECR credential
# refresh below.
if ! command -v aws >/dev/null 2>&1; then
  curl -s "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
  unzip -q /tmp/awscliv2.zip -d /tmp
  /tmp/aws/install
fi

# A self-managed cluster doesn't get EKS's built-in ECR integration. This
# refreshes a Kubernetes imagePullSecret from the node's own IAM role every
# 6 hours (ECR tokens expire after 12h) - simple and sufficient at this scale,
# documented as a known simplification versus a managed-cluster equivalent.
cat > /usr/local/bin/refresh-ecr-secret.sh <<'INNEREOF'
#!/bin/bash
set -euo pipefail
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
REGION="eu-central-1"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
TOKEN=$(aws ecr get-login-password --region "$REGION")
/usr/local/bin/kubectl create secret docker-registry regcred \
  --docker-server="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com" \
  --docker-username=AWS \
  --docker-password="$TOKEN" \
  --namespace=default \
  --dry-run=client -o yaml | /usr/local/bin/kubectl apply -f -
INNEREOF
chmod +x /usr/local/bin/refresh-ecr-secret.sh
/usr/local/bin/refresh-ecr-secret.sh

cat > /etc/cron.d/refresh-ecr-secret <<'CRONEOF'
0 */6 * * * root /usr/local/bin/refresh-ecr-secret.sh >> /var/log/refresh-ecr-secret.log 2>&1
CRONEOF
