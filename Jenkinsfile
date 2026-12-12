pipeline {
    agent any

    options {
        timestamps()
        disableConcurrentBuilds()
    }

    environment {
        AWS_DEFAULT_REGION = 'us-east-1'
        AWS_PAGER = ''
        ECR_REPOSITORY = 'ecommerce-application'
        CFN_STACK = 'Assignment6-Infrastructure'
        CODEDEPLOY_APP = 'Assignment6-Capstone-App'
        CODEDEPLOY_GROUP = 'Assignment6-Production'
        AUDIT_TABLE = 'Assignment6-Audit-Logs'

        S3_BUCKET = 'assignment6-codedeploy-12345'
        VPC_ID = 'vpc-05a0b5512d31cf206'
        SUBNET_ID = 'subnet-0c1a486a2a6524e76'
        KEY_NAME = 'cicd'
        MY_IP = '45.127.46.102/32'
    }

    stages {
        stage('1 - Checkout') {
            steps {
                checkout scm
                script {
                    env.COMMIT_SHA = sh(
                        script: 'git rev-parse HEAD',
                        returnStdout: true
                    ).trim()
                    env.DEPLOYER = env.BUILD_USER_ID ?: 'jenkins'
                }
            }
        }

        stage('2 - Linting') {
            steps {
                sh '''
                    python3 -m venv .venv
                    . .venv/bin/activate
                    pip install -r requirements-dev.txt
                    flake8 app tests --max-line-length=120
                '''
            }
        }

        stage('3 - Unit Testing') {
            steps {
                sh '''
                    . .venv/bin/activate
                    pytest -v
                '''
            }
        }

        stage('4 - Docker Build') {
            steps {
                script {
                    env.ACCOUNT_ID = sh(
                        script: 'aws sts get-caller-identity --query Account --output text',
                        returnStdout: true
                    ).trim()

                    env.ECR_REGISTRY = "${env.ACCOUNT_ID}.dkr.ecr.${env.AWS_DEFAULT_REGION}.amazonaws.com"
                    env.ECR_URI = "${env.ECR_REGISTRY}/${env.ECR_REPOSITORY}"
                    env.IMAGE_TAG = env.COMMIT_SHA.take(12)
                    env.IMAGE_URI = "${env.ECR_URI}:${env.IMAGE_TAG}"
                }

                sh 'docker build -t "$IMAGE_URI" .'
            }
        }

        stage('5 - Trivy Security Scan') {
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

        stage('6 - Push Image to ECR') {
            steps {
                sh '''
                    aws ecr get-login-password --region "$AWS_DEFAULT_REGION" |
                    docker login --username AWS --password-stdin "$ECR_REGISTRY"

                    docker push "$IMAGE_URI"
                '''
            }
        }

        stage('7 - CloudFormation Provisioning') {
            steps {
                sh '''
                    aws cloudformation deploy \
                      --template-file infrastructure/assignment6-infrastructure.yaml \
                      --stack-name "$CFN_STACK" \
                      --parameter-overrides \
                        VpcId="$VPC_ID" \
                        SubnetId="$SUBNET_ID" \
                        KeyName="$KEY_NAME" \
                        MyIP="$MY_IP" \
                      --capabilities CAPABILITY_IAM \
                      --no-fail-on-empty-changeset \
                      --region "$AWS_DEFAULT_REGION"
                '''
            }
        }

        stage('8 - Prepare CodeDeploy Package') {
            steps {
                sh '''
                    printf '%s' "$IMAGE_URI" > deployment/image-uri.txt
                    chmod +x deployment/hooks/*.sh
                    cd deployment
                    zip -r ../assignment6-deployment.zip .
                '''
            }
        }

        stage('9 - Upload Package to S3') {
            steps {
                sh '''
                    aws s3 cp assignment6-deployment.zip \
                      "s3://$S3_BUCKET/releases/$BUILD_NUMBER/assignment6.zip"
                '''
            }
        }

        stage('10 - CodeDeploy Rolling Deployment') {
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

        stage('11 - Verify Deployment') {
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
                env.BUILD_DURATION_SEC = String.valueOf(
                    (currentBuild.duration / 1000L).longValue()
                )
                env.FINAL_STATUS = currentBuild.currentResult ?: 'UNKNOWN'
            }

            sh '''
                python3 - <<'PY'
import json
import os
from datetime import datetime, timezone

item = {
    "build_id": {"S": os.environ.get("BUILD_TAG", "unknown")},
    "commit_sha": {"S": os.environ.get("COMMIT_SHA", "unknown")},
    "deployer": {"S": os.environ.get("DEPLOYER", "jenkins")},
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
                  --region "$AWS_DEFAULT_REGION"
            '''
        }
    }
}
