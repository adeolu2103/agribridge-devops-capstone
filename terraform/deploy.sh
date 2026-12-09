
#!/bin/bash

set -Eeuo pipefail

# AgriBridge deployment configuration.
AWS_REGION="eu-west-2"
AWS_ACCOUNT_ID="358529446700"
NAMESPACE="agribridge"
RELEASE_NAME="agribridge"

# Validate the deployment arguments.
if [[ $# -ne 2 ]]; then
  echo "Usage: deploy.sh <40-character-git-commit-sha> <package-directory>"
  exit 1
fi

IMAGE_TAG="$1"
PACKAGE_DIR="$2"

if [[ ! "$IMAGE_TAG" =~ ^[a-f0-9]{40}$ ]]; then
  echo "ERROR: Image tag must be a 40-character lowercase Git SHA."
  exit 1
fi

if [[ ! -d "$PACKAGE_DIR" ]]; then
  echo "ERROR: Deployment package directory does not exist."
  exit 1
fi

echo "Starting AgriBridge deployment: ${IMAGE_TAG}"

# Use the root-owned K3s kubeconfig for SSM deployment commands.
export KUBECONFIG="/etc/rancher/k3s/k3s.yaml"

# Confirm required deployment tools are available.
for command in aws kubectl helm jq curl; do
  if ! command -v "$command" >/dev/null 2>&1; then
    echo "ERROR: Required command is missing: $command"
    exit 1
  fi
done

# Retrieve the current EC2 public IP using IMDSv2.
# This avoids relying on a hardcoded IP or a paid Elastic IP.
echo "Discovering current EC2 public IP..."

IMDS_TOKEN=$(curl -fsS \
  --connect-timeout 2 \
  --max-time 5 \
  -X PUT \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" \
  http://169.254.169.254/latest/api/token)

if [[ -z "$IMDS_TOKEN" ]]; then
  echo "ERROR: Could not obtain an EC2 metadata token."
  exit 1
fi

PUBLIC_IP=$(curl -fsS \
  --connect-timeout 2 \
  --max-time 5 \
  -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" \
  http://169.254.169.254/latest/meta-data/public-ipv4)

if [[ ! "$PUBLIC_IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
  echo "ERROR: EC2 returned an invalid public IPv4 address."
  exit 1
fi

IFS='.' read -r octet1 octet2 octet3 octet4 <<< "$PUBLIC_IP"

for octet in "$octet1" "$octet2" "$octet3" "$octet4"; do
  if (( 10#$octet > 255 )); then
    echo "ERROR: EC2 returned an invalid public IPv4 address."
    exit 1
  fi
done

INGRESS_HOST="agribridge.${PUBLIC_IP}.nip.io"

echo "Current public IP discovered successfully."
echo "AgriBridge ingress hostname: ${INGRESS_HOST}"

# Wait for the K3s Kubernetes API to become ready.
echo "Waiting for Kubernetes to become ready..."

KUBERNETES_READY=false

for attempt in {1..30}; do
  if kubectl get nodes >/dev/null 2>&1; then
    KUBERNETES_READY=true
    break
  fi

  echo "Kubernetes is not ready yet (${attempt}/30). Retrying..."
  sleep 10
done

if [[ "$KUBERNETES_READY" != "true" ]]; then
  echo "ERROR: Kubernetes did not become ready within five minutes."
  exit 1
fi

echo "Kubernetes is ready."

# Install or upgrade cert-manager.
echo "Installing cert-manager..."

helm upgrade --install cert-manager \
  oci://quay.io/jetstack/charts/cert-manager \
  --namespace cert-manager \
  --create-namespace \
  --version v1.21.3 \
  --set crds.enabled=true \
  --wait \
  --timeout 5m

echo "Waiting for cert-manager deployments..."

kubectl rollout status deployment/cert-manager \
  --namespace cert-manager \
  --timeout=180s

kubectl rollout status deployment/cert-manager-webhook \
  --namespace cert-manager \
  --timeout=180s

kubectl rollout status deployment/cert-manager-cainjector \
  --namespace cert-manager \
  --timeout=180s

echo "cert-manager is ready."

# Prepare a private temporary working directory for deployment secrets.
WORK_DIR="$(mktemp -d)"
chmod 700 "$WORK_DIR"

cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

# Use the package directory already extracted by the SSM document.
CHART_DIR="${PACKAGE_DIR}/charts/agribridge"
POSTGRES_MANIFEST="${PACKAGE_DIR}/k8s/postgres.yaml"
REDIS_MANIFEST="${PACKAGE_DIR}/k8s/redis.yaml"
ISSUER_MANIFEST="${PACKAGE_DIR}/k8s/letsencrypt-production-issuer.yaml"

# Confirm that the expected deployment files exist.
for file in \
  "$CHART_DIR/Chart.yaml" \
  "$CHART_DIR/values.yaml" \
  "$POSTGRES_MANIFEST" \
  "$REDIS_MANIFEST" \
  "$ISSUER_MANIFEST"; do
  if [[ ! -f "$file" ]]; then
    echo "ERROR: Deployment package is missing: $file"
    exit 1
  fi
done

# Retrieve application secrets from AWS Secrets Manager.
echo "Retrieving application secrets..."

SECRET_FILE="${WORK_DIR}/application-secrets.json"

aws secretsmanager get-secret-value \
  --secret-id "agribridge/development/app" \
  --query "SecretString" \
  --output text \
  --region "$AWS_REGION" \
  > "$SECRET_FILE"

chmod 600 "$SECRET_FILE"

# Validate required secret fields without displaying their values.
jq -e '
  (.PGPASSWORD | type) == "string" and
  (.PGPASSWORD | length) > 0 and
  (.JWT_SECRET | type) == "string" and
  (.JWT_SECRET | length) > 0 and
  (.SEED_PASSWORD | type) == "string" and
  (.SEED_PASSWORD | length) > 0
' "$SECRET_FILE" >/dev/null

# Build a Kubernetes Secret manifest without exposing secret values.
K8S_SECRET_FILE="${WORK_DIR}/application-secret.yaml"

jq -n \
  --arg namespace "$NAMESPACE" \
  --slurpfile secret "$SECRET_FILE" \
  '{
    apiVersion: "v1",
    kind: "Secret",
    metadata: {
      name: "agribridge-secrets",
      namespace: $namespace
    },
    type: "Opaque",
    data: {
      PGPASSWORD: ($secret[0].PGPASSWORD | @base64),
      JWT_SECRET: ($secret[0].JWT_SECRET | @base64),
      SEED_PASSWORD: ($secret[0].SEED_PASSWORD | @base64)
    }
  }' > "$K8S_SECRET_FILE"

chmod 600 "$K8S_SECRET_FILE"

# Create or update the Kubernetes application secret.
kubectl create namespace "$NAMESPACE" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f "$K8S_SECRET_FILE"

# Refresh the ECR image pull secret.
echo "Refreshing ECR authentication..."

ECR_PASSWORD_FILE="${WORK_DIR}/ecr-password"
DOCKER_CONFIG_FILE="${WORK_DIR}/dockerconfig.json"

aws ecr get-login-password \
  --region "$AWS_REGION" \
  > "$ECR_PASSWORD_FILE"

chmod 600 "$ECR_PASSWORD_FILE"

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

chmod 600 "$DOCKER_CONFIG_FILE"

kubectl create secret generic ecr-registry \
  --namespace "$NAMESPACE" \
  --type=kubernetes.io/dockerconfigjson \
  --from-file=.dockerconfigjson="$DOCKER_CONFIG_FILE" \
  --dry-run=client -o yaml | kubectl apply -f -

# Deploy PostgreSQL and Redis.
echo "Applying database and cache manifests..."

kubectl apply -f "$POSTGRES_MANIFEST"
kubectl apply -f "$REDIS_MANIFEST"

# Wait for PostgreSQL and Redis to become ready.
echo "Waiting for PostgreSQL..."

kubectl rollout status deployment/agribridge-postgresql \
  --namespace "$NAMESPACE" \
  --timeout=180s

echo "Waiting for Redis..."

kubectl rollout status deployment/agribridge-redis \
  --namespace "$NAMESPACE" \
  --timeout=120s

# Create the Let's Encrypt production ClusterIssuer.
echo "Applying Let's Encrypt production ClusterIssuer..."

kubectl apply -f "$ISSUER_MANIFEST"

echo "Waiting for Let's Encrypt production issuer..."

kubectl wait \
  --for=condition=Ready \
  clusterissuer/letsencrypt-production \
  --timeout=120s

# Deploy the AgriBridge application using immutable Git SHA images.
# Override the ingress hostname with the current EC2 public IP.
echo "Deploying AgriBridge application..."

helm upgrade --install "$RELEASE_NAME" "$CHART_DIR" \
  --namespace "$NAMESPACE" \
  --set-string api.image.repository="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/agribridge-api" \
  --set-string api.image.tag="$IMAGE_TAG" \
  --set-string web.image.repository="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/agribridge-web" \
  --set-string web.image.tag="$IMAGE_TAG" \
  --set-string 'imagePullSecrets[0].name=ecr-registry' \
  --set-string ingress.host="$INGRESS_HOST" \
  --atomic \
  --wait \
  --timeout 5m

echo "AgriBridge deployment completed successfully."
echo "Application hostname: https://${INGRESS_HOST}"
