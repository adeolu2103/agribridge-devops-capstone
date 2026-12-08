#!/bin/bash

set -Eeuo pipefail

# Log installation output for troubleshooting.
exec > >(tee -a /var/log/agribridge-bootstrap.log) 2>&1

echo "Starting AgriBridge server initialisation..."

# Pin tool versions for reproducible deployment.
AWS_CLI_VERSION="2.43.2"
HELM_VERSION="4.3.2"
INSTALL_K3S_VERSION="v1.34.13+k3s1"

# Install the utilities required by the deployment process.
dnf install -y curl-minimal jq tar gzip unzip

# Create a temporary working directory and remove it on exit.
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

cd "$WORK_DIR"

# Install the pinned AWS CLI version.
echo "Installing AWS CLI ${AWS_CLI_VERSION}..."

AWS_ARCHIVE="awscli-exe-linux-x86_64-${AWS_CLI_VERSION}.zip"

curl -fsSL \
  "https://awscli.amazonaws.com/${AWS_ARCHIVE}" \
  -o "$AWS_ARCHIVE"

unzip -q "$AWS_ARCHIVE"

if [ -x /usr/local/aws-cli/v2/current/bin/aws ]; then
  ./aws/install \
    --install-dir /usr/local/aws-cli \
    --bin-dir /usr/local/bin \
    --update
else
  ./aws/install \
    --install-dir /usr/local/aws-cli \
    --bin-dir /usr/local/bin
fi

aws --version

# Confirm the expected AWS CLI version was installed.
aws --version 2>&1 | grep -Fq "aws-cli/${AWS_CLI_VERSION}"

# Install the pinned Helm version.
echo "Installing Helm ${HELM_VERSION}..."

HELM_ARCHIVE="helm-v${HELM_VERSION}-linux-amd64.tar.gz"
HELM_SHA256="d1c0278d46beab79582d7e50f5b3dc206944ba8e577cde618513fd07daa53983"

curl -fsSL \
  "https://get.helm.sh/${HELM_ARCHIVE}" \
  -o "$HELM_ARCHIVE"

# Verify the official release checksum before installation.
echo "${HELM_SHA256}  ${HELM_ARCHIVE}" | sha256sum --check -

tar -xzf "$HELM_ARCHIVE" -C "$WORK_DIR"

install -o root -g root -m 0755 \
  "$WORK_DIR/linux-amd64/helm" \
  /usr/local/bin/helm

helm version --short

# Confirm the expected Helm version was installed.
helm version --short | grep -q "^v${HELM_VERSION}"

# Enable Kubernetes Secrets encryption at rest.
install -d -m 0755 /etc/rancher/k3s

cat > /etc/rancher/k3s/config.yaml <<'EOF'
secrets-encryption: true
EOF

chmod 600 /etc/rancher/k3s/config.yaml

# Pin the K3s release for reproducible deployments.
export INSTALL_K3S_VERSION

# Install K3s as a single-node Kubernetes server.
export INSTALL_K3S_EXEC="server --write-kubeconfig-mode 600"

# Give the Kubernetes node a recognisable name.
export K3S_NODE_NAME="agribridge-development"

echo "Installing K3s ${INSTALL_K3S_VERSION}..."

# Download and install K3s.
curl -sfL https://get.k3s.io | sh -
# Install the automatic ECR credential refresh script.
cat > /usr/local/bin/agribridge-refresh-ecr.sh <<'EOF'
#!/bin/bash

set -Eeuo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin"
export AWS_REGION="eu-west-2"
export KUBECONFIG="/etc/rancher/k3s/k3s.yaml"

AWS_ACCOUNT_ID="358529446700"
NAMESPACE="agribridge"

umask 077
WORK_DIR="$(mktemp -d)"
chmod 700 "$WORK_DIR"
trap 'rm -rf "$WORK_DIR"' EXIT

ECR_PASSWORD_FILE="${WORK_DIR}/ecr-password"
DOCKER_CONFIG_FILE="${WORK_DIR}/dockerconfig.json"

aws ecr get-login-password \
  --region "$AWS_REGION" \
  > "$ECR_PASSWORD_FILE"

jq -n \
  --arg username "AWS" \
  --rawfile password "$ECR_PASSWORD_FILE" \
  --arg server "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com" \
  '{
    auths: {
      ($server): {
        username: $username,
        password: ($password | rtrimstr("\n")),
        auth: (($username + ":" + ($password | rtrimstr("\n"))) | @base64)
      }
    }
  }' > "$DOCKER_CONFIG_FILE"

kubectl create namespace "$NAMESPACE" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl create secret generic ecr-registry \
  --namespace "$NAMESPACE" \
  --type=kubernetes.io/dockerconfigjson \
  --from-file=.dockerconfigjson="$DOCKER_CONFIG_FILE" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "ECR image-pull credentials refreshed successfully."
EOF

chmod 700 /usr/local/bin/agribridge-refresh-ecr.sh
# Create the systemd service for ECR credential refresh.
cat > /etc/systemd/system/agribridge-ecr-refresh.service <<'EOF'
[Unit]
Description=Refresh AgriBridge Amazon ECR image-pull credentials
After=k3s.service
Requires=k3s.service

[Service]
Type=oneshot
User=root
ExecStart=/usr/local/bin/agribridge-refresh-ecr.sh
Restart=on-failure
RestartSec=60
EOF
# Create the systemd timer for automatic ECR credential refresh.
cat > /etc/systemd/system/agribridge-ecr-refresh.timer <<'EOF'
[Unit]
Description=Refresh AgriBridge ECR credentials every six hours

[Timer]
OnBootSec=2min
OnUnitActiveSec=6h
Unit=agribridge-ecr-refresh.service

[Install]
WantedBy=timers.target
EOF
# Register and enable the automatic ECR refresh timer.
systemctl daemon-reload
systemctl enable --now agribridge-ecr-refresh.timer

# Confirm the Kubernetes client is available.
kubectl version --client

echo "AgriBridge server initialisation completed successfully."
