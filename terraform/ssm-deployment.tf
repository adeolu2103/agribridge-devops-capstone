resource "aws_ssm_document" "deploy" {
  name            = "AgriBridge-Deploy"
  document_type   = "Command"
  document_format = "YAML"

  content = <<-YAML
    schemaVersion: "2.2"
    description: "Download and deploy AgriBridge using an immutable Git commit SHA."
    parameters:
      imageTag:
        type: String
        description: "The 40-character Git commit SHA used for the deployment."
        allowedPattern: "^[a-f0-9]{40}$"
    mainSteps:
      - action: aws:runShellScript
        name: deployAgriBridge
        inputs:
          runCommand:
            - |
              set -Eeuo pipefail

              AWS_REGION="eu-west-2"
              S3_BUCKET="agribridge-tf-state-9a1002e8-eu-west-2"
              IMAGE_TAG="{{ imageTag }}"

              WORK_DIR="$(mktemp -d)"
              trap 'rm -rf "$WORK_DIR"' EXIT

              ARTIFACT_KEY="deployment-artifacts/$${IMAGE_TAG}/agribridge-deploy.tar.gz"
              ARTIFACT_FILE="$${WORK_DIR}/agribridge-deploy.tar.gz"
              PACKAGE_DIR="$${WORK_DIR}/package"

              echo "Downloading AgriBridge deployment package..."

              aws s3 cp \
                "s3://$${S3_BUCKET}/$${ARTIFACT_KEY}" \
                "$${ARTIFACT_FILE}" \
                --region "$${AWS_REGION}" \
                --only-show-errors

              mkdir -p "$${PACKAGE_DIR}"

              if tar -tzf "$${ARTIFACT_FILE}" | grep -Eq '(^/|(^|/)\.\.(/|$))'; then
                echo "ERROR: Deployment archive contains an unsafe path."
                exit 1
              fi

              tar -xzf "$${ARTIFACT_FILE}" -C "$${PACKAGE_DIR}"

              if [ ! -f "$${PACKAGE_DIR}/deploy.sh" ]; then
                echo "ERROR: deploy.sh is missing from the deployment package."
                exit 1
              fi

              install -d -o root -g root -m 0755 /opt/agribridge

              install -o root -g root -m 0755 \
                "$${PACKAGE_DIR}/deploy.sh" \
                /opt/agribridge/deploy.sh

              echo "Starting AgriBridge deployment..."

              /opt/agribridge/deploy.sh "$${IMAGE_TAG}" "$${PACKAGE_DIR}"
  YAML

  tags = {
    Name = "agribridge-development-deployment"
  }
}
