#!/bin/bash
set -e

REGION="ap-south-1"

IMAGE_URI=$(cat /opt/assignment6/image-uri.txt)

echo "Logging in to Amazon ECR"

aws ecr get-login-password --region "$REGION" |
docker login --username AWS --password-stdin \
$(echo "$IMAGE_URI" | cut -d/ -f1)

echo "Pulling new Docker image"

docker pull "$IMAGE_URI"

echo "Stopping previous container if running"

docker stop assignment6-app || true
docker rm assignment6-app || true

echo "Starting new application container"

docker run -d \
--restart always \
-p 80:5000 \
--name assignment6-app \
"$IMAGE_URI"

echo "Container deployment completed"
