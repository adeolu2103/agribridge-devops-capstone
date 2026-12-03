
#!/bin/bash

set -Eeuo pipefail

# Log installation output for troubleshooting.
exec > >(tee -a /var/log/agribridge-bootstrap.log) 2>&1

echo "Starting AgriBridge server initialisation..."

# Install curl if it is not already available.
dnf install -y curl

# Pin the K3s release for reproducible deployments.
export INSTALL_K3S_VERSION="v1.34.13+k3s1"

# Install K3s as a single-node Kubernetes server.
export INSTALL_K3S_EXEC="server --write-kubeconfig-mode 600"

# Give the Kubernetes node a recognisable name.
export K3S_NODE_NAME="agribridge-development"

# Download and install K3s.
curl -sfL https://get.k3s.io | sh -

echo "AgriBridge K3s installation completed."
