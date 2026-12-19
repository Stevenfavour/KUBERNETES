#!/usr/bin/env bash
set -euo pipefail

# Authenticate Docker to AWS ECR for the given environment
# Usage: ./scripts/ecr-login.sh dev|prod
ENVIRONMENT="${1:-dev}"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REGION="eu-central-1"

aws ecr get-login-password --region "${REGION}" | docker login --username AWS --password-stdin "${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

echo "Logged in to ECR for environment ${ENVIRONMENT}"