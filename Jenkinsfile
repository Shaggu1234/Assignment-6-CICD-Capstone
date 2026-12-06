
pipeline {
    agent any

    options {
        timestamps()
        disableConcurrentBuilds()
    }

    environment {
        AWS_DEFAULT_REGION = 'ap-south-1'
        ECR_REPOSITORY = 'assignment6-app'
        CFN_STACK = 'Assignment6-Infrastructure'
        CODEDEPLOY_APP = 'Assignment6-Capstone-App'
        CODEDEPLOY_GROUP = 'Assignment6-Production'
        AUDIT_TABLE = 'Assignment6-Audit-Logs'
    }

    stages {

        stage('Stage 1 - Checkout') {
            steps {
                checkout scm

                script {
                    env.COMMIT_SHA = sh(
                        script: 'git rev-parse HEAD',
                        returnStdout: true
                    ).trim()

                    env.DEPLOYER =
                        env.BUILD_USER_ID ?: 'jenkins'
                }
            }
        }

        stage('Linting') {
            steps {
                sh '''
                    python3 -m venv .venv
                    . .venv/bin/activate
                    pip install -r requirements.txt
                    ruff check app tests
                '''
            }
        }

        stage('Unit Testing') {
            steps {
                sh '''
                    . .venv/bin/activate
                    pytest -v
                '''
            }
        }

        stage('Docker Build') {
            steps {
                script {
                    env.ACCOUNT_ID = sh(
                        script: 'aws sts get-caller-identity --query Account --output text',
                        returnStdout: true
                    ).trim()

                    env.ECR_URI =
                        "${env.ACCOUNT_ID}.dkr.ecr.${env.AWS_DEFAULT_REGION}.amazonaws.com/${env.ECR_REPOSITORY}"

                    env.IMAGE_TAG = env.COMMIT_SHA.take(12)
                    env.IMAGE_URI =
                        "${env.ECR_URI}:${env.IMAGE_TAG}"
                }

                sh '''
                    docker build -t "$IMAGE_URI" .
                '''
            }
        }

        stage('Security Vulnerability Scan') {
            steps {
                sh '''
                    trivy image \
                      --severity CRITICAL \
                      --exit-code 1 \
                      --no-progress \
                      "$IMAGE_URI"
                '''
            }
        }

        stage('Stage 2 - Push to Amazon ECR') {
            steps {
                sh '''
                    aws ecr get-login-password \
                    --region "$AWS_DEFAULT_REGION" |
                    docker login \
                    --username AWS \
                    --password-stdin "$ECR_URI"

                    docker push "$IMAGE_URI"
                '''
            }
        }

        stage('Stage 3 - CloudFormation Provisioning') {
            steps {
                sh '''
                    aws cloudformation deploy \
                      --template-file infrastructure/infrastructure.yaml \
                      --stack-name "$CFN_STACK" \
                      --parameter-overrides \
                        VpcId="$VPC_ID" \
                        SubnetId="$SUBNET_ID" \
                        KeyName="$KEY_NAME" \
                        MyIP="$MY_IP" \
                      --capabilities CAPABILITY_IAM \
                      --region "$AWS_DEFAULT_REGION"
                '''
            }
        }

        stage('Prepare Deployment Package') {
            steps {
                sh '''
                    mkdir -p deployment/hooks

                    printf '%s' "$IMAGE_URI" \
                    > deployment/image-uri.txt

                    chmod +x deployment/hooks/*.sh

                    cd deployment
                    zip -r ../assignment6-deployment.zip .
                    cd ..
                '''
            }
        }

        stage('Upload Revision to S3') {
            steps {
                sh '''
                    aws s3 cp assignment6-deployment.zip \
                    "s3://$S3_BUCKET/releases/$BUILD_NUMBER/assignment6.zip"
                '''
            }
        }

        stage('Stage 4 - CodeDeploy Rolling Deployment') {
            steps {
                script {
                    env.DEPLOYMENT_ID = sh(
                        script: '''
                            aws deploy create-deployment \
                              --application-name "$CODEDEPLOY_APP" \
                              --deployment-group-name "$CODEDEPLOY_GROUP" \
                              --deployment-config-name CodeDeployDefault.OneAtATime \
                              --s3-location bucket="$S3_BUCKET",key="releases/$BUILD_NUMBER/assignment6.zip",bundleType=zip \
                              --description "Assignment 6 build $BUILD_NUMBER" \
                              --query deploymentId \
                              --output text
                        ''',
                        returnStdout: true
                    ).trim()
                }

                sh '''
                    aws deploy wait deployment-successful \
                    --deployment-id "$DEPLOYMENT_ID"
                '''
            }
        }

        stage('Deployment Verification') {
            steps {
                sh '''
                    aws deploy get-deployment \
                    --deployment-id "$DEPLOYMENT_ID"
                '''
            }
        }
    }

    post {
        always {
            script {
                env.BUILD_DURATION_SEC =
                    String.valueOf(
                        Math.round(currentBuild.duration / 1000.0)
                    )

                env.FINAL_STATUS =
                    currentBuild.currentResult ?: 'UNKNOWN'

                env.AUDIT_DEPLOYER =
                    env.BUILD_USER_ID ?: 'jenkins'
            }

            sh '''
                python3 - <<'PY'
import json
import os
import subprocess
from datetime import datetime, timezone

item = {
    "build_id": {"S": os.environ.get("BUILD_TAG", "unknown")},
    "commit_sha": {"S": os.environ.get("COMMIT_SHA", "unknown")},
    "deployer": {"S": os.environ.get("AUDIT_DEPLOYER", "jenkins")},
    "timestamp": {"S": datetime.now(timezone.utc).isoformat()},
    "build_duration": {"N": os.environ.get("BUILD_DURATION_SEC", "0")},
    "deployment_status": {"S": os.environ.get("FINAL_STATUS", "UNKNOWN")},
    "deployment_id": {"S": os.environ.get("DEPLOYMENT_ID", "not-created")}
}

with open("audit-item.json", "w") as f:
    json.dump(item, f)
PY

                aws dynamodb put-item \
                  --table-name "$AUDIT_TABLE" \
                  --item file://audit-item.json \
                  --region "$AWS_DEFAULT_REGION" || true
            '''
        }
    }
}
