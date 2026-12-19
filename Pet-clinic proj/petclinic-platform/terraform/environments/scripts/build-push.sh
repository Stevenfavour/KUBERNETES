#!/usr/bin/env bash
set -euo pipefail

# Build and push Docker images for all services to ECR using amd64 platform.
# Requires Maven to build JARs and a shared Dockerfile at
# spring-petclinic-microservices/docker/Dockerfile.

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"

# Explicit map: local service directory name -> ECR repository suffix.
# ECR repo naming is petclinic-<environment>-<suffix>. Keep this in sync
# with the actual repos in ECR — do not derive one name from the other.
declare -A SERVICE_MAP=(
  [spring-petclinic-config-server]=config-server
  [spring-petclinic-discovery-server]=discovery-server
  [spring-petclinic-api-gateway]=api-gateway
  [spring-petclinic-customers-service]=customers-service
  [spring-petclinic-visits-service]=visits-service
  [spring-petclinic-vets-service]=vets-service
  [spring-petclinic-genai-service]=genai-service
  [spring-petclinic-admin-server]=admin-server
)

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REGION="eu-central-1"
ENVIRONMENT="dev" # adjust as needed

# Ensure Docker buildx is set up
if ! docker buildx inspect > /dev/null 2>&1; then
  docker buildx create --use
fi

for SERVICE_DIR_NAME in "${!SERVICE_MAP[@]}"; do
  ECR_SERVICE_NAME="${SERVICE_MAP[$SERVICE_DIR_NAME]}"
  echo "Building $SERVICE_DIR_NAME (ECR repo: petclinic-${ENVIRONMENT}-${ECR_SERVICE_NAME})..."

  SERVICE_DIR="${PROJECT_ROOT}/spring-petclinic-microservices/${SERVICE_DIR_NAME}"
  if [ ! -d "$SERVICE_DIR" ]; then
    echo "Warning: Service directory $SERVICE_DIR does not exist, skipping."
    continue
  fi

  # Build JAR using Maven (skip tests for speed)
  (cd "$SERVICE_DIR" && mvn -B clean package -DskipTests)

  # Find the actual repackaged jar (exclude the .jar.original leftover
  # left behind by the Spring Boot repackage step)
  JAR_FILE=$(find "$SERVICE_DIR/target" -maxdepth 1 -name "*.jar" ! -name "*.jar.original" | head -n1)
  if [ -z "$JAR_FILE" ]; then
    echo "Error: no jar found in $SERVICE_DIR/target, skipping."
    continue
  fi
  ARTIFACT_NAME="target/$(basename "$JAR_FILE" .jar)"

  IMAGE_TAG="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com/petclinic-${ENVIRONMENT}-${ECR_SERVICE_NAME}:latest"
  echo "Building Docker image $IMAGE_TAG"
  docker buildx build \
    --platform linux/amd64 \
    -f "${PROJECT_ROOT}/spring-petclinic-microservices/docker/Dockerfile" \
    --build-arg ARTIFACT_NAME="$ARTIFACT_NAME" \
    -t "$IMAGE_TAG" \
    --push \
    "$SERVICE_DIR"
  echo "Pushed $IMAGE_TAG"
done

echo "All done."